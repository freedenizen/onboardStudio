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

    /// What Coaching, Analysis and Replay have of a session: it, or why there is nothing of it to show.
    struct Shown {
        var session: TelemetrySession?
        var problem: String?
        /// Its file was read, and the laps the Logbook lists are not in it (#981).
        var isWithoutItsLaps = false
    }

    /// The entry's session for a window that shows its laps.
    func sessionWithLaps(for entry: LogbookEntry) async -> Shown {
        guard let session = await session(for: entry) else {
            return Shown(
                problem: "The session's file could not be read. It may have moved: Show in Finder in the Logbook says "
                    + "where it was.")
        }
        guard (self.entry(id: entry.id) ?? entry).listsLaps(missingFrom: session) else {
            return Shown(session: session)
        }
        return Shown(
            problem: "The file has no laps of its own, and the start/finish line saved for the circuit now does not "
                + "time the laps the Logbook has for it. The Logbook keeps their times and figures.",
            isWithoutItsLaps: true)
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
        drop(readings.reached(in: known, by: mappings))
    }

    /// The sessions held without the laps the Logbook lists, their circuit's line having moved (#981): a
    /// line saved since may time them, so they are read again when next asked for, and at once by the
    /// windows that show one.
    func dropSessionsWithoutTheirLaps() {
        drop(
            Set(sessions.filter { id, session in entry(id: id)?.listsLaps(missingFrom: session) ?? false }.keys))
    }

    private func drop(_ reached: Set<UUID>) {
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
            if written.outcome == .missing || written.outcome == .unreadable { unread.append(id) }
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
