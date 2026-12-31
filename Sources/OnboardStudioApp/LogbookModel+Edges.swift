import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - Circuits' edges, measured from their aerial photos (#918)

/// The laps edges are measured from are those of these sessions, each read from this file and timed by these
/// lines (#981, #992).
struct EdgeLapsKey: Equatable {
    let sessions: EdgeMeasurementPlan.Sessions
    let sources: [UUID: EdgeNote.LapsSource]
}

extension LogbookModel {
    /// After every reload, and whenever a circuit's photo has come: the edges of each configuration that has a
    /// photo, a timed session and no edges yet are measured, one after another and off the main thread.
    /// Bookkeeping, not an edit: no step of Undo. One the photo is not clear enough for is remembered, with the
    /// session and the photo, and not tried again until there is another of either; and with the sessions whose laps
    /// were not to be had, until they are (#992).
    func measureNewEdges() {
        guard hasLoaded, !isMeasuringEdges, nextEdges() != nil else { return }
        isMeasuringEdges = true
        Task { @MainActor in
            defer { isMeasuringEdges = false }
            // Tried again at the next reload, not at once: the file may be back by then.
            var unread: Set<String> = []
            var tried: Set<String> = []
            // Asked for again each time, as sessions may have been added and a sheet opened meanwhile.
            while let due = nextEdges(after: tried) {
                tried.insert(due.attempt)
                edgesAttempted[due.attempt] = []
                if await !measure(due) { unread.insert(due.attempt) }
            }
            for attempt in unread { edgesAttempted[attempt] = nil }
        }
    }

    /// The next to measure: not one tried in this run, whose photo could not be read or whose edges could
    /// not be written, and not the one somebody is looking at in Track Edges…. Nor one of `tried`, those of this round,
    /// for another file alone: one that is being copied is another every time it is looked at, and waits for the next.
    private func nextEdges(after tried: Set<String> = []) -> EdgeMeasurementPlan.Due? {
        edgesDue().first { due in
            guard trackEdges?.key != due.key else { return false }
            guard let missing = edgesAttempted[due.attempt] else { return true }
            guard tried.contains(due.attempt) else {
                return !missing.areAsTried(in: due.sessions, source: lapsSource(of:))
            }
            return !missing.map(\.withoutFile).areAsTried(in: due.sessions) { lapsSource(of: $0)?.withoutFile }
        }
    }

    /// The lines that may time the laps of `sessions` now (#981).
    private static func lapLines(of sessions: EdgeMeasurementPlan.Sessions) -> [UUID: LapLines] {
        LogbookReferences.lapLines(for: sessions.all, in: .app)
    }

    private func edgesDue() -> [EdgeMeasurementPlan.Due] {
        let photos = AerialPhotos.shared.records
        // Without the notes, edges somebody took away could come back.
        guard !photos.isEmpty, let notes = AerialPhotoStore.app.edgeNotes() else { return [] }
        let edged = Set(trackDefinitions.filter { $0.edges != nil }.map(\.id))
        return EdgeMeasurementPlan.due(
            in: entries, photos: photos, notes: notes, gps: .app, source: lapsSource(of:), hasEdges: edged.contains)
    }

    /// What says which laps the session's file has now; `nil` when it is not there.
    private func lapsSource(of entry: LogbookEntry) -> EdgeNote.LapsSource? {
        LogbookReferences.lapsSource(of: entry, through: mappings, tracks: .app)
    }

    /// Track Edges… opening on a configuration that is due: measured now, as it would have been by itself.
    func measureEdgesIfDue(at key: String) async {
        if let due = edgesDue().first(where: { $0.key == key }) { await measure(due) }
    }

    /// False when the file of the session to measure along could not be read, so that nothing was measured.
    @discardableResult private func measure(_ due: EdgeMeasurementPlan.Due) async -> Bool {
        let (tracks, store) = (TrackLibrary.app, AerialPhotoStore.app)
        // As they are before the files are read, so a line saved meanwhile has it tried again.
        let tried = LogbookReferences.lapsSources(of: due.sessions.all, through: mappings, tracks: tracks)
        let reading = await edgeLaps(of: due.sessions, priority: .utility)
        edgesAttempted[due.attempt] = due.missing(from: reading, tried: tried)
        guard let laps = reading.laps else { return false }
        let found = await Task.detached(priority: .utility) { () -> Result<TrackEdges, EdgeMeasurement.Refusal>? in
            guard let photo = store.photo(for: due.circuit.id) else { return nil }
            return laps.flatMap { EdgeMeasurement.measure(photo, along: $0) }
        }.value
        // Somebody may have removed the edges, drawn some or added a session while these were being measured.
        guard EdgeMeasurementPlan.isWanted(due, now: edgesDue()) else { return true }
        switch found {
        case nil: break
        case .success(let edges):
            guard tracks.definition(id: due.key)?.edges == nil else { break }
            try? tracks.setEdges(edges, id: due.key) { Self.definition(for: due.key) }
            try? store.setEdgeNote(nil, for: due.key)
        case .failure(let refusal):
            guard let note = due.note(of: refusal, from: reading, tried: tried, source: lapsSource(of:)) else { break }
            try? store.setEdgeNote(note, for: due.key)
        }
        return true
    }

    /// The laps the edges are measured from (#956): each file read once, away from the main thread, unless the Logbook
    /// holds the session already or these were the last asked for. A reading that missed a file is not kept: the file may
    /// be back the next time.
    func edgeLaps(of sessions: EdgeMeasurementPlan.Sessions, priority: TaskPriority = .userInitiated) async
        -> EdgeMeasurement.Reading
    {
        let ids = Set(sessions.all.map(\.id))
        while true {
            let sources = LogbookReferences.lapsSources(of: sessions.all, through: mappings, tracks: .app)
            let key = EdgeLapsKey(sessions: sessions, sources: sources)
            if let reading = edgeLaps[key] { return reading }
            let asked = readingKeys(of: ids)
            let tracks = TrackLibrary.app
            // Not one held without its laps: a line or its file may be another since.
            let held = self.sessions.filter { id, _ in ids.contains(id) && sessionLines[id] == nil }
            let mappings = mappings
            let read = await Task.detached(priority: priority) {
                EdgeMeasurement.Laps.read(sessions) {
                    held[$0.id]
                        ?? LogbookReferences.load($0, as: mappings.reading(for: $0).withoutLoggers, tracks: tracks)
                }
            }.value
            // Another mapping came into force while the files were read (#931): read again.
            guard asked == readingKeys(of: ids) else { continue }
            // Or a line was saved that may time the laps that were missing.
            guard read.hasAllLaps || sources.mapValues(\.lines) == Self.lapLines(of: sessions) else { continue }
            if read.isWhole { edgeLaps.keepOnly(read, for: key, from: ids) }
            return read
        }
    }

    /// Whether edges measured on a satellite picture (#942) are to be kept without anybody saying so, as those
    /// measured on a photo are: there are none, and nobody took them away.
    private func wantsMeasured(at key: String) -> Bool {
        guard let notes = AerialPhotoStore.app.edgeNotes() else { return false }
        return notes[key]?.isRemoved != true && TrackLibrary.app.definition(id: key)?.edges == nil
    }

    /// Track Edges… has measured the configuration keyed `key` on a satellite picture, from the laps of `sessions`: what
    /// it found is kept, or why it found nothing. The picture is not.
    func keepMeasured(
        _ found: Result<TrackEdges, EdgeMeasurement.Refusal>, at key: String,
        from sessions: EdgeMeasurementPlan.Sessions
    ) {
        guard wantsMeasured(at: key) else { return }
        switch found {
        case .success(let edges):
            try? TrackLibrary.app.setEdges(edges, id: key) { Self.definition(for: key) }
            try? AerialPhotoStore.app.setEdgeNote(nil, for: key)
        case .failure(let refusal):
            try? AerialPhotoStore.app.setEdgeNote(EdgeNote(session: sessions.newest.id, refusal: refusal), for: key)
        }
    }

    /// A definition to keep the edges on, for a circuit nothing has been kept for.
    private static func definition(for key: String) -> TrackDefinition? {
        CircuitCatalog.circuit(id: CircuitKey.base(of: key)).map { circuit in
            TrackDefinition(
                circuitID: circuit.id, configuration: CircuitKey.configuration(of: key), name: circuit.name,
                latitude: circuit.latitude, longitude: circuit.longitude)
        }
    }

    /// Keeps `edges` for the circuit and configuration keyed `key` as Track Edges… was done with them, or
    /// takes them away for `nil`, as one step of the Logbook window's Undo. Edges taken away are not measured
    /// again by themselves. Undo puts back the edges and nothing else.
    func saveTrackEdges(_ edges: TrackEdges?, for key: String, undo: UndoManager?) {
        saveTrackEdges(edges, note: edges == nil ? EdgeNote(isRemoved: true) : nil, for: key, undo: undo)
    }

    private func saveTrackEdges(_ edges: TrackEdges?, note: EdgeNote?, for key: String, undo: UndoManager?) {
        let store = AerialPhotoStore.app
        let before = TrackLibrary.app.definition(id: key)?.edges
        let noteBefore = store.edgeNotes()?[key]
        guard edges?.sanitised() != before else { return }
        // Before the edges, whose change is what would measure them again.
        try? store.setEdgeNote(note, for: key)
        do {
            try TrackLibrary.app.setEdges(edges, id: key) { Self.definition(for: key) }
        } catch {
            try? store.setEdgeNote(noteBefore, for: key)
            return
        }
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.saveTrackEdges(before, note: noteBefore, for: key, undo: undo) }
        }
        undo?.setActionName("Edit Track Edges")
    }
}
