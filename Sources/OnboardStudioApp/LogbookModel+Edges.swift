import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - Circuits' edges, measured from their aerial photos (#918)

extension LogbookModel {
    /// After every reload, and whenever a circuit's photo has come: the edges of each configuration that has a
    /// photo, a timed session and no edges yet are measured, one after another and off the main thread.
    /// Bookkeeping, not an edit: no step of Undo. One the photo is not clear enough for is remembered, with the
    /// session and the photo, and not tried again until there is another of either.
    func measureNewEdges() {
        guard hasLoaded, !isMeasuringEdges, nextEdges() != nil else { return }
        isMeasuringEdges = true
        Task { @MainActor in
            defer { isMeasuringEdges = false }
            // Asked for again each time, as sessions may have been added and a sheet opened meanwhile.
            while let due = nextEdges() {
                edgesAttempted.insert(Self.attempt(due))
                await measure(due)
            }
        }
    }

    /// The next to measure: not one tried in this run, whose session could not be read or whose edges could
    /// not be written, and not the one somebody is looking at in Track Edges….
    private func nextEdges() -> EdgeMeasurementPlan.Due? {
        edgesDue().first { !edgesAttempted.contains(Self.attempt($0)) && trackEdges?.key != $0.key }
    }

    private static func attempt(_ due: EdgeMeasurementPlan.Due) -> String {
        "\(due.key)|\(due.sessions.newest.id)|\(due.sessions.reference.id)|\(due.picture)"
    }

    private func edgesDue() -> [EdgeMeasurementPlan.Due] {
        let photos = AerialPhotos.shared.records
        // Without the notes, edges somebody took away could come back.
        guard !photos.isEmpty, let notes = AerialPhotoStore.app.edgeNotes() else { return [] }
        let edged = Set(trackDefinitions.filter { $0.edges != nil }.map(\.id))
        return EdgeMeasurementPlan.due(
            in: entries, photos: photos, notes: notes, gps: .app, hasEdges: edged.contains)
    }

    /// Track Edges… opening on a configuration that is due: measured now, as it would have been by itself.
    func measureEdgesIfDue(at key: String) async {
        if let due = edgesDue().first(where: { $0.key == key }) { await measure(due) }
    }

    private func measure(_ due: EdgeMeasurementPlan.Due) async {
        let (tracks, store) = (TrackLibrary.app, AerialPhotoStore.app)
        let laps = await edgeLaps(of: due.sessions, priority: .utility)
        let found = await Task.detached(priority: .utility) { () -> Result<TrackEdges, EdgeMeasurement.Refusal>? in
            guard let laps, let photo = store.photo(for: due.circuit.id) else { return nil }
            return laps.flatMap { EdgeMeasurement.measure(photo, along: $0) }
        }.value
        // Somebody may have removed the edges, drawn some or added a session while these were being measured.
        guard EdgeMeasurementPlan.isWanted(due, now: edgesDue()) else { return }
        switch found {
        case nil: return
        case .success(let edges):
            guard tracks.definition(id: due.key)?.edges == nil else { return }
            try? tracks.setEdges(edges, id: due.key) { Self.definition(for: due.key) }
            try? store.setEdgeNote(nil, for: due.key)
        case .failure(let refusal):
            let note = EdgeNote(session: due.sessions.newest.id, picture: due.picture, refusal: refusal)
            try? store.setEdgeNote(note, for: due.key)
        }
    }

    /// The laps the edges are measured from (#956): each file read once, away from the main thread, unless the Logbook
    /// holds the session already or these were the last asked for. `nil` when none could be read.
    func edgeLaps(of sessions: EdgeMeasurementPlan.Sessions, priority: TaskPriority = .userInitiated) async
        -> Result<EdgeMeasurement.Laps, EdgeMeasurement.Refusal>?
    {
        if let edgeLaps, edgeLaps.sessions == sessions { return .success(edgeLaps.laps) }
        let ids = Set(([sessions.reference] + sessions.others).map(\.id))
        let (tracks, held) = (TrackLibrary.app, self.sessions.filter { ids.contains($0.key) })
        let read = await Task.detached(priority: priority) {
            EdgeMeasurement.Laps.read(sessions) { held[$0.id] ?? LogbookReferences.load($0, tracks: tracks) }
        }.value
        if case .success(let laps) = read { edgeLaps = (sessions, laps) }
        return read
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
