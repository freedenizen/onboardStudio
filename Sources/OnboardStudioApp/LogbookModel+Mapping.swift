import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - The attribute mapping of a session, a car and all sessions (#931)

extension LogbookModel {
    /// Every level as it is now: the cars' and the one for all sessions, a session's own being on it.
    var mappings: LogbookMappings {
        // A video opened on its own asks before the Logbook has been read.
        LogbookMappings(
            allSessions: allSessionsMapping, processing: allSessionsProcessing,
            cars: hasLoaded ? cars : AppLogbook.shared.cars())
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
        (allSessionsMapping, allSessionsProcessing) = (.inSettings(), .inSettings())
        reload()
        let change = try result.get()
        return change.isEmpty ? nil : LogbookMappingStep(change, cars: cars)
    }

    /// Hears the mapping for all sessions, or their calculated fields, changed: in the Attributes window of a
    /// video, by Undo, or in the preferences. Any preference written says so, so what is there is compared first.
    func watchMappingForAllSessions() {
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.mappingForAllSessionsMayHaveChanged() }
        }
    }

    private func mappingForAllSessionsMayHaveChanged() {
        let (mapping, processing) = (AttributeMappingTable.inSettings(), DataProcessing.inSettings())
        guard mapping != allSessionsMapping || processing != allSessionsProcessing else { return }
        (allSessionsMapping, allSessionsProcessing) = (mapping, processing)
        if hasLoaded { readForMappings() } else { dropReadings() }
    }

    // MARK: - Reading a session

    /// The entry's session with the reading in force for it (`SessionReading`), read once off the main thread and kept
    /// until another is. Whoever asks is never handed one read with a mapping or a processing that has gone
    /// meanwhile: the file is read again first.
    func session(for entry: LogbookEntry) async -> TelemetrySession? {
        let tracks = TrackLibrary.app
        return await LogbookReferences.readCurrent {
            // As it is now: a window may hold it from before its car or its mapping changed.
            let entry = self.entry(id: entry.id) ?? entry
            return (entry, mappings.reading(for: entry))
        } lines: { entry in
            LogbookReferences.lapLines(for: entry, in: .app)
        } read: { entry, reading in
            // One held without its laps says with which lines, and only that one's are looked up.
            if let cached = sessions[entry.id], cached.readingKey == reading.key,
                sessionLines[entry.id].map({ $0 == LogbookReferences.lapLines(for: entry, in: tracks) }) ?? true,
                await !Self.hasLoggerBack(cached, of: reading)
            {
                return (cached, sessionLines[entry.id])
            }
            readings.note(entry, mappings: mappings)
            let (loaded, tried) = await Task.detached(priority: .userInitiated) {
                // Before the file, so a line saved meanwhile is another than these.
                let lines = LogbookReferences.lapLines(for: entry, in: tracks)
                let loaded = LogbookReferences.load(entry, as: reading, tracks: tracks)
                return (loaded, loaded.flatMap { entry.listsLaps(missingFrom: $0) ? lines : nil })
            }.value
            // Not over one of the mapping in force now, or timed as it is now (#934), when this is no longer it.
            if let loaded, readingKeys(of: [entry.id]).values.allSatisfy({ $0 == loaded.readingKey }),
                self.entry(id: entry.id)?.isTimed(as: .init(entry)) ?? true
            {
                sessions[entry.id] = loaded
                sessionLines.note(tried, for: entry.id)
            }
            return (loaded, tried)
        }
    }

    /// Whether another logger's file that was gone when `session` was read is there again (#936). Looked for away from
    /// the main thread: a disk may be slow to say.
    private static func hasLoggerBack(_ session: TelemetrySession, of reading: SessionReading) async -> Bool {
        guard !session.loggersNotFound.isEmpty else { return false }
        return await Task.detached { LogbookReferences.hasLoggerBack(session, of: reading) }.value
    }

    /// The entry's session for a window that shows its laps, or why there are none to show.
    func sessionWithLaps(for entry: LogbookEntry) async -> (session: TelemetrySession?, problem: LapsUnavailable?) {
        let read = await session(for: entry)
        let problem = LapsUnavailable(self.entry(id: entry.id) ?? entry, readAs: read)
        return (problem == nil ? read : nil, problem)
    }

    /// The sessions of `tried` with other lines now, or gone (#981), which it then forgets. Nothing is read
    /// for the others, of which nearly all sessions are.
    func takeChanged(_ tried: inout LapLinesTried) -> Set<UUID> {
        guard !tried.sessions.isEmpty else { return [] }
        return tried.takeChanged(
            now: LogbookReferences.lapLines(for: tried.sessions.compactMap { entry(id: $0) }, in: .app))
    }

    /// Keeps a session somebody else read as the file is, with nothing of the Logbook's, when that is how it is in force, so
    /// that `session(for:)` does not read its file a second time. Not one without the laps the Logbook lists
    /// (#981): with which lines they were looked for is not said, and `session(for:)` has to know.
    func keepUnmapped(_ session: TelemetrySession, of id: UUID) {
        guard sessions[id] == nil, session.readingKey.isEmpty, let entry = entry(id: id),
            readingKeys(of: [id])[id]?.isEmpty == true, !entry.listsLaps(missingFrom: session)
        else { return }
        readings.note(entry, mappings: mappings)
        sessions[id] = session
        sessionLines.note(nil, for: id)
    }

    /// The reading in force now for each of these sessions, by its key.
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
        let tracks = TrackLibrary.app
        while true {
            if let cached = carComparisons[key] { return cached }
            let (mappings, asked) = (mappings, readingKeys(of: ids))
            let (first, second) = (entry(id: first.id) ?? first, entry(id: second.id) ?? second)
            let made = await Task.detached(priority: .userInitiated) {
                CarVersusCar.make(
                    first: first, firstCar: firstCar, second: second, secondCar: secondCar, through: mappings,
                    tracks: tracks, units: units)
            }.value
            // Another mapping came into force meanwhile, or one was timed another way (#934): compared again.
            let isCurrent = [first, second].allSatisfy { entry(id: $0.id)?.isTimed(as: .init($0)) ?? true }
            guard asked == readingKeys(of: ids), isCurrent else { continue }
            if let made { carComparisons.keep(made, for: key, from: ids) }
            return made
        }
    }

    /// Forgets everything made from the sessions another mapping has come into force for or that are timed
    /// another way (#934), and from those held without their laps that have other lines to be timed by now
    /// (#981), and has the windows that show one read it again.
    func dropReadings() {
        // Before the Logbook has been read, a video's window reads single sessions of it.
        let known = hasLoaded ? entries : readings.sessions.compactMap { AppLogbook.shared.entry(id: $0) }
        let reached = readings.reached(in: known, by: mappings).union(
            takeChanged(&sessionLines))
        guard !reached.isEmpty else { return }
        for id in reached { sessions[id] = nil }
        carComparisons.forget(from: reached)
        edgeLaps.forget(from: reached)
        readingsDropped += 1
        for source in CoachingTarget.shared.sessionSources where source.readsAny(of: reached) {
            source.mappingChanged()
        }
        LapAnalysisModel.sessionsChanged(reached)
        ReplayModel.shared.sessionsChanged(reached)
    }

    // MARK: - Reading the figures again

    /// After every reload, and when the mapping for all sessions or a circuit's line changes: what was
    /// read with another mapping, or without its laps by other lines, than now is dropped, and the sessions
    /// whose kept figures were are read again in the background (`LogbookMappingReader`).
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
            if written.outcome == .missing || written.outcome == .unreadable { unread.append(id) }
        }
        return unread
    }

    /// Reads the best lap's corners of these sessions again, by their circuit's turns and names now.
    func readCorners(of ids: [UUID]) async {
        for id in ids {
            let written = await figureWriter.write(id, keepingModified: false) { entry, mappings, tracks in
                LogbookReferences.readCorners(of: &entry, through: mappings, tracks: tracks)
            }
            cornerLines.note(written.outcome == .unreadable ? written.lines : nil, for: id)
        }
        reload()
    }
}
