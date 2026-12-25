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

    /// Writes rows of one level's table or of several, as one step of the mappings' own Undo, *Change
    /// Attribute Mapping* (`mappingUndo`), and reads the figures of the sessions it reaches again in the
    /// background (`mappingReading`).
    func changeMappings(_ edits: [LogbookMappingEdit]) {
        if let step = try? write({ try AppLogbook.shared.changeMappings(edits) }) { mappingUndo.record(step) }
    }

    func makeMappingUndo() -> LogbookMappingUndo {
        LogbookMappingUndo { [unowned self] step in try write { try AppLogbook.shared.takeBack(step) } }
    }

    /// Makes a change of mappings and shows it; `nil` when there was nothing to change.
    private func write(_ change: () throws -> LogbookChange) throws -> LogbookMappingStep? {
        let result = Result(catching: change)
        allSessionsMapping = .inSettings()
        reload()
        let change = try result.get()
        return change.isEmpty ? nil : LogbookMappingStep(change, cars: cars)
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
    /// until another mapping is. Whoever asks is never handed one read with a mapping that has gone
    /// meanwhile: the file is read again first.
    func session(for entry: LogbookEntry) async -> TelemetrySession? {
        let tracks = TrackLibrary.app
        return await LogbookReferences.readCurrent {
            // As it is now: a window may hold it from before its car or its mapping changed.
            let entry = self.entry(id: entry.id) ?? entry
            return (entry, mappings.inForce(for: entry))
        } read: { entry, mapping in
            if let cached = sessions[entry.id], cached.mappingKey == mapping.readingKey { return cached }
            readings.note(entry, mappings: mappings)
            let loaded = await Task.detached(priority: .userInitiated) {
                LogbookReferences.load(entry, mapping: mapping, tracks: tracks)
            }.value
            // Not over one of the mapping in force now, when this is no longer it.
            if let loaded, readingKeys(of: [entry.id]).values.allSatisfy({ $0 == loaded.mappingKey }) {
                sessions[entry.id] = loaded
            }
            return loaded
        }
    }

    /// Keeps a session somebody else read with no mapping at all, when that is how it is in force, so
    /// that `session(for:)` does not read its file a second time.
    func keepUnmapped(_ session: TelemetrySession, of id: UUID) {
        guard sessions[id] == nil, session.mappingKey.isEmpty, let entry = entry(id: id),
            readingKeys(of: [id])[id]?.isEmpty == true
        else { return }
        readings.note(entry, mappings: mappings)
        sessions[id] = session
    }

    /// The mapping in force now for each of these sessions, by its key.
    func readingKeys(of ids: Set<UUID>) -> [UUID: String] {
        mappings.readingKeys(of: ids.compactMap { entry(id: $0) })
    }

    /// Two cars' best laps compared (#354), read once per pair of sessions.
    func carComparison(first: LogbookEntry, firstCar: String, second: LogbookEntry, secondCar: String) async
        -> CarVersusCar?
    {
        // Written in the app's units, as the chart beside it is drawn (#464).
        let setting = SpeedUnitSetting(rawValue: UserDefaults.standard.value(for: Preferences.speedUnit))
        let units = CoachingUnits.following(setting ?? .automatic)
        let key = "\(first.id)|\(second.id)|\(units.speed.symbol)"
        let ids: Set = [first.id, second.id]
        while true {
            if let cached = carComparisons[key] { return cached }
            let (mappings, asked) = (mappings, readingKeys(of: ids))
            let (first, second) = (entry(id: first.id) ?? first, entry(id: second.id) ?? second)
            let made = await Task.detached(priority: .userInitiated) {
                CarVersusCar.make(
                    first: first, firstCar: firstCar, second: second, secondCar: secondCar, through: mappings,
                    units: units)
            }.value
            // Another mapping came into force meanwhile: compared again.
            guard asked == readingKeys(of: ids) else { continue }
            if let made { carComparisons.keep(made, for: key, from: ids) }
            return made
        }
    }

    /// Forgets everything made from the sessions another mapping has come into force for, and has the
    /// windows that show one read it again.
    private func dropReadings() {
        // Before the Logbook has been read, a video's window reads single sessions of it.
        let known = hasLoaded ? entries : readings.sessions.compactMap { AppLogbook.shared.entry(id: $0) }
        let reached = readings.reached(in: known, by: mappings)
        guard !reached.isEmpty else { return }
        for id in reached { sessions[id] = nil }
        carComparisons.forget(from: reached)
        edgeLaps.forget(from: reached)
        readingsDropped += 1
        if let source = CoachingTarget.shared.logbookSource, reached.contains(source.entry.id) {
            source.mappingChanged()
        }
        LapAnalysisModel.shared.mappingChanged(of: reached)
        ReplayModel.shared.mappingChanged(of: reached)
    }

    // MARK: - Reading the figures again

    /// After every reload, and when the mapping for all sessions or a circuit's line changes: what was
    /// read with another mapping than the one in force is dropped, and the sessions whose kept figures
    /// were are read again in the background (`LogbookMappingReader`).
    func readForMappings() {
        dropReadings()
        mappingReader.read(entries, through: mappings, tracks: .app)
    }

    /// Everything read from a file in the background is written through this, corners and splits too,
    /// so that none can put an older reading over a newer one.
    func makeFigureWriter() -> LogbookFigureWriter {
        LogbookFigureWriter(
            logbook: { AppLogbook.shared }, mappings: { [unowned self] in mappings }, tracks: { TrackLibrary.app })
    }

    func makeMappingReader() -> LogbookMappingReader {
        LogbookMappingReader(
            writer: figureWriter,
            changed: { [unowned self] in mappingReading = $0 },
            kept: { [unowned self] in replaceEntry(with: $0) },
            rested: { [unowned self] in
                // The car's grip limit, learned from the figures just read, is in the open windows too.
                readingsDropped += 1
                LapAnalysisModel.shared.readGripTargetAgain()
                // Those it left to this: figures due for another reason, of a session it could not read.
                readFiguresAgain()
            })
    }

    /// Reads the laps of these sessions again, as the driver asked (`LapReadingOffer`, #498). Returns
    /// those whose file could not be read; they are left as they were.
    func readLapsAgain(of ids: [UUID]) async -> [UUID] {
        var unread: [UUID] = []
        for id in ids {
            let written = await figureWriter.write(id, keepingModified: false, withLaps: true) {
                entry, mappings, tracks in
                LogbookReferences.readLapsAgain(of: &entry, through: mappings, tracks: tracks)
            }
            if written.outcome == .missing { unread.append(id) }
        }
        return unread
    }

    /// Reads the best lap's corners of these sessions again, by their circuit's turns and names now.
    func readCorners(of ids: [UUID]) async {
        for id in ids {
            await figureWriter.write(id, keepingModified: false) { entry, mappings, tracks in
                LogbookReferences.readCorners(of: &entry, through: mappings, tracks: tracks)
            }
        }
        reload()
    }
}
