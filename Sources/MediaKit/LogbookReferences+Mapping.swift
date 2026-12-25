import Foundation
import ProjectModel
import TelemetryKit

/// A session's kept figures and the attribute mapping in force for it (#931): read again from its file
/// when they were read with another. Written by `LogbookFigureWriter`.
extension LogbookReferences {
    /// The entry's session for its figures to be read from: through `mapping`, and with the laps the
    /// entry lists. A file with no laps of its own was timed by its circuit's line when it was added;
    /// read without that line it has none, so it is read with the line in `tracks` when that is still
    /// the one that times them.
    static func sessionForFigures(
        of entry: LogbookEntry, mapping: AttributeMappingTable, tracks: TrackLibrary?
    ) -> TelemetrySession? {
        guard let session = load(entry, mapping: mapping, tracks: tracks) else { return nil }
        guard !entry.laps.isEmpty, session.laps.isEmpty, !entry.isRuns, let tracks, let url = entry.resolveFile(),
            let definition = definition(for: entry, in: tracks), let line = definition.startFinish
        else { return session }
        var settings = entry.readingSettings(mapping: mapping)
        settings.lapLine = line
        settings.turnNames = definition.turnNames
        settings.turnsSetByHand = definition.turnsSetByHand
        settings.cornerLabels = definition.cornerLabels
        guard let timed = try? ProjectCompiler.importData(at: url, settings: settings), entry.timesLapsAlike(timed)
        else { return session }
        return timed
    }

    /// The entries whose figures are to be read again for the mapping in force for them, each with what
    /// it is to be read with, as short text: those `LogbookMappings.due(in:)` says, and those with the
    /// figures of their laps left behind (`LapFiguresBehind`) whose circuit has another line now than the
    /// one they were looked for with. Without `tracks` the second are not known.
    public static func dueForMapping(
        in entries: [LogbookEntry], through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> [UUID: String] {
        var due = mappings.due(in: entries)
        for entry in entries where due[entry.id] == nil && lapFiguresAreDue(entry, tracks: tracks) {
            let line = tracks.flatMap { definition(for: entry, in: $0)?.startFinish }
            due[entry.id] = "\(entry.figuresMappingKey ?? "") \(line.map { "\($0)" } ?? "")"
        }
        return due
    }

    private static func lapFiguresAreDue(_ entry: LogbookEntry, tracks: TrackLibrary?) -> Bool {
        guard let behind = entry.lapFiguresBehind, let tracks else { return false }
        return definition(for: entry, in: tracks)?.startFinish != behind.line
    }

    /// Reads the entry's figures again from its file when they were read with another mapping than the
    /// one in force for it, on the entry alone: nothing is saved. Slow when there is something to read;
    /// call it off the main thread. An entry whose file cannot be read keeps its figures, and says so
    /// (`LogbookEntry.unreadMappingKey`) when the file was there.
    @discardableResult
    public static func readFigures(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        let mapping = mappings.inForce(for: entry)
        let key = mapping.readingKey
        let isDue = entry.needsReading(withMapping: key)
        guard isDue || lapFiguresAreDue(entry, tracks: tracks) else { return .nothingToDo }
        guard let file = entry.resolveFile(), FileManager.default.fileExists(atPath: file.path) else { return .missing }
        let line = tracks.flatMap { definition(for: entry, in: $0)?.startFinish }
        guard let session = sessionForFigures(of: entry, mapping: mapping, tracks: tracks) else {
            if isDue { entry.unreadMappingKey = key }
            entry.lapFiguresBehind?.line = line
            return .unreadable
        }
        entry.readFiguresForMapping(of: session, line: line)
        return .read
    }

    /// Reads the best lap's corners again from the entry's file, on the entry alone, by its circuit's
    /// turns and names as they are in `tracks`.
    public static func readCorners(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        guard var session = load(entry, through: mappings, tracks: tracks) else { return .missing }
        // The best lap is not one the driver left out (#554), here as when the laps are read.
        session.lapMarks = entry.lapMarks
        entry.readCorners(of: session)
        return .read
    }

    /// Reads what an entry from an earlier build has not been given, or has from a reading since
    /// corrected: its laps' sectors and speeds (#557), its GPS (#555), its top speed and distance (#753)
    /// and its grip (#558). `held` is its session, when it is in memory already; one read with another
    /// mapping than the one in force is not used.
    public static func readWhatIsMissing(
        of entry: inout LogbookEntry, held: TelemetrySession?, through mappings: LogbookMappings,
        tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        guard entry.needsAReading else { return .nothingToDo }
        let mapping = mappings.inForce(for: entry)
        let usable = held.flatMap { $0.mappingKey == mapping.readingKey ? $0 : nil }
        guard var session = usable ?? load(entry, mapping: mapping, tracks: tracks) else { return .missing }
        session.lapMarks = entry.lapMarks
        if entry.needsSplitReading { entry.readSplits(of: session) }
        if entry.needsGPSReading { entry.readGPS(of: session) }
        if entry.needsFigureReading { entry.readFigures(of: session) }
        if entry.needsGripReading { entry.readGrip(of: session) }
        return .read
    }

    /// Reads a session until what was read is what the Logbook would read now (#931). `inForce` gives the
    /// entry and the mapping in force for it as they are when asked; a mapping changed while the file
    /// was being read has it read again, so whoever waited is never handed the old reading.
    @MainActor public static func readCurrent(
        inForce: () -> (entry: LogbookEntry, mapping: AttributeMappingTable),
        read: (LogbookEntry, AttributeMappingTable) async -> TelemetrySession?
    ) async -> TelemetrySession? {
        while true {
            let (entry, mapping) = inForce()
            let session = await read(entry, mapping)
            if inForce().mapping.readingKey == mapping.readingKey { return session }
        }
    }

    /// The mapping in force for the session whose own file is at `url`, known by its bytes; empty when
    /// the Logbook has no such session. A file kept with a session as another logger's (#841) is not its
    /// own, and no mapping of the Logbook is for it.
    public static func mappingInForce(forFileAt url: URL, in logbook: Logbook) -> AttributeMappingTable {
        guard let hash = try? LogbookEntry.hash(of: url).hex,
            let entry = logbook.entries().first(where: { $0.file.contentHash == hash })
        else { return AttributeMappingTable() }
        return logbook.mappings().inForce(for: entry)
    }
}
