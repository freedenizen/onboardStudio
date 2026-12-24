import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - The attribute mapping of a session, a car and all sessions (#931)

extension LogbookModel {
    /// Every level as it is now: the cars' and the one for all sessions, a session's own being on it.
    var mappings: LogbookMappings {
        // A video opened on its own asks before the Logbook has been read.
        LogbookMappings(allSessions: allSessionsMapping, cars: hasLoaded ? cars : AppLogbook.shared.cars())
    }

    /// Writes rows of one level's table or of several, as one step of the Logbook's Undo, *Change
    /// Attribute Mapping*, and reads the figures of the sessions it reaches again in the background
    /// (`mappingReading`). With no undo manager — the Logbook window has not been open — it is done all
    /// the same, with no step to take back.
    func changeMappings(_ edits: [LogbookMappingEdit], undo: UndoManager?) {
        guard let change = try? AppLogbook.shared.changeMappings(edits), !change.isEmpty else {
            reload()
            return
        }
        allSessionsMapping = .inSettings()
        reload()
        register(change, name: LogbookEditName.changingMapping, undo: undo)
    }

    /// Hears the mapping for all sessions changed: in the Attributes window of a video, by Undo, or in
    /// the preferences. Any preference written says so, so what is there is compared first.
    func watchMappingForAllSessions() {
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.mappingForAllSessionsMayHaveChanged() }
        }
    }

    private func mappingForAllSessionsMayHaveChanged() {
        let now = AttributeMappingTable.inSettings()
        guard now != allSessionsMapping else { return }
        allSessionsMapping = now
        if hasLoaded { readForMappings() } else { dropReadings() }
    }

    // MARK: - Reading a session

    /// The entry's session through the mapping in force for it, read once off the main thread and kept
    /// until another mapping is.
    func session(for entry: LogbookEntry) async -> TelemetrySession? {
        // As it is now: a window may hold it from before its car or its mapping changed.
        let entry = self.entry(id: entry.id) ?? entry
        let mapping = mappings.inForce(for: entry)
        if let cached = sessions[entry.id], cached.mappingKey == mapping.readingKey { return cached }
        let tracks = TrackLibrary.app
        let loaded = await Task.detached(priority: .userInitiated) {
            LogbookReferences.load(entry, mapping: mapping, tracks: tracks)
        }.value
        // Changed while it was read: the next to ask reads it anew.
        if let loaded, mappings.inForce(for: self.entry(id: entry.id) ?? entry).readingKey == mapping.readingKey {
            sessions[entry.id] = loaded
        }
        return loaded
    }

    /// Forgets every session read with another mapping than the one in force for it now, and what was
    /// made from it, and has the windows that show one read it again.
    private func dropReadings() {
        let mappings = mappings
        var dropped: Set<UUID> = []
        for (id, session) in sessions {
            guard let entry = entry(id: id), mappings.inForce(for: entry).readingKey != session.mappingKey else {
                continue
            }
            dropped.insert(id)
        }
        guard !dropped.isEmpty else { return }
        for id in dropped { sessions[id] = nil }
        readingsDropped += 1
        carComparisons = carComparisons.filter { key, _ in !dropped.contains { key.contains($0.uuidString) } }
        if let read = edgeLaps?.sessions, !dropped.isDisjoint(with: ([read.reference] + read.others).map(\.id)) {
            edgeLaps = nil
        }
        if let source = CoachingTarget.shared.logbookSource, dropped.contains(source.entry.id) {
            source.mappingChanged()
        }
        LapAnalysisModel.shared.mappingChanged(of: dropped)
        ReplayModel.shared.mappingChanged(of: dropped)
    }

    // MARK: - Reading the figures again

    /// After every reload, and when the mapping for all sessions changes: the sessions whose kept
    /// figures were read with another mapping than the one in force for them, read again one at a time
    /// off the main thread, with no step of Undo — the mapping was the edit. What a session's figures
    /// were read with is kept on it, so quitting part-way loses nothing: the rest are due at the next
    /// launch. One whose file is there and cannot be read says so on itself and is left until its
    /// mapping changes; one whose file is not there is looked for again at the next launch.
    func readForMappings() {
        dropReadings()
        let mappings = mappings
        let due = mappings.due(in: entries)
        let unreadable = entries.filter { entry in
            entry.unreadMappingKey != nil && entry.couldNotBeRead(withMapping: mappings.inForce(for: entry).readingKey)
        }
        var queue = mappingReading
        queue.set(
            due: entries.compactMap { entry in due[entry.id].map { (entry.id, $0) } },
            unreadable: Set(unreadable.map(\.id)))
        // Said only when there is something to say: views watch it.
        if queue != mappingReading { mappingReading = queue }
        guard !isReadingMappings, mappingReading.isReading else { return }
        isReadingMappings = true
        Task { @MainActor in
            while let id = mappingReading.next() { mappingReading.finish(await readForMapping(id)) }
            isReadingMappings = false
            // Those it left to this: figures due for another reason, of a session it could not read.
            readFiguresAgain()
        }
    }

    private func readForMapping(_ id: UUID) async -> MappingReadingQueue.Outcome {
        guard let entry = AppLogbook.shared.entry(id: id) else { return .nothingToDo }
        let (mappings, tracks) = (mappings, TrackLibrary.app)
        let (read, outcome) = await Task.detached(priority: .utility) {
            var read = entry
            let outcome = LogbookReferences.readFigures(of: &read, through: mappings, tracks: tracks)
            return (read, outcome)
        }.value
        guard outcome == .read || outcome == .unreadable else { return outcome }
        // Written here, on the main actor, as every edit is: neither can overwrite the other.
        do {
            if let kept = try LogbookReferences.keepFigures(
                of: read, in: AppLogbook.shared, through: self.mappings)
            {
                replaceEntry(with: kept)
                return outcome
            }
        } catch {
            // It could not be written: tried at the next launch, and not over and over in this one.
            return .missing
        }
        // Changed while it was read, and due again if it still is.
        Task { @MainActor in readForMappings() }
        return .nothingToDo
    }
}
