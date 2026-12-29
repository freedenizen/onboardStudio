import Foundation
import ProjectModel
import TelemetryKit

/// A session's kept figures and the reading in force for it (#931, #935, `SessionReading`): read again from its file
/// when they were read with another. Written by `LogbookFigureWriter`.
extension LogbookReferences {
    /// The entries whose figures are to be read again for the mapping in force for them, each with what
    /// it is to be read with, as short text: those `LogbookMappings.due(in:)` says, and those with the
    /// figures of their laps left behind (`LapFiguresBehind`) whose circuit has other lines now than
    /// those they were looked for with. Without `tracks` the second are not known.
    public static func dueForMapping(
        in entries: [LogbookEntry], through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> [UUID: String] {
        var due = mappings.due(in: entries)
        for entry in entries where due[entry.id] == nil && lapFiguresAreDue(entry, tracks: tracks) {
            let lines = tracks.map { lapLines(for: entry, in: $0).inOrder } ?? []
            due[entry.id] = "\(entry.figuresMappingKey ?? "") \(lines)"
        }
        return due
    }

    private static func lapFiguresAreDue(_ entry: LogbookEntry, tracks: TrackLibrary?) -> Bool {
        guard let behind = entry.lapFiguresBehind, let tracks else { return false }
        return lapLines(for: entry, in: tracks) != behind.lines
    }

    /// Reads the entry's figures again from its file when they were read with another mapping than the
    /// one in force for it, on the entry alone: nothing is saved. Slow when there is something to read;
    /// call it off the main thread. An entry whose file cannot be read keeps its figures, and says so
    /// (`LogbookEntry.unreadMappingKey`) when the file was there.
    @discardableResult
    public static func readFigures(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        let reading = mappings.reading(for: entry)
        let key = reading.figuresKey
        let isDue = entry.needsReading(withMapping: key)
        guard isDue || lapFiguresAreDue(entry, tracks: tracks) else { return .nothingToDo }
        guard let file = entry.resolveFile(), FileManager.default.fileExists(atPath: file.path) else { return .missing }
        let lines = tracks.map { lapLines(for: entry, in: $0) } ?? LapLines()
        guard let (session, timing) = loadTimed(entry, as: reading, tracks: tracks) else {
            if isDue { entry.unreadMappingKey = key }
            entry.lapFiguresBehind?.lines = lines
            return .unreadable
        }
        entry.readFiguresForMapping(of: session, lines: lines)
        entry.note(timing, of: session)
        return .read
    }

    /// Reads the best lap's corners again from the entry's file, on the entry alone, by its circuit's
    /// turns and names as they are in `tracks`. `.unreadable`, with the corners it has kept, when the file
    /// was read without the laps the entry lists (#981).
    public static func readCorners(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        guard var (session, timing) = loadTimed(entry, through: mappings, tracks: tracks) else { return .missing }
        entry.note(timing, of: session)
        guard !entry.listsLaps(missingFrom: session) else { return .unreadable }
        // The best lap is not one the driver left out (#554), here as when the laps are read.
        session.lapMarks = entry.lapMarks
        entry.readCorners(of: session)
        return .read
    }

    /// Reads what an entry from an earlier build has not been given, or has from a reading since
    /// corrected: its laps' sectors and speeds (#557), its GPS (#555), its top speed and distance (#753)
    /// and its grip (#558). `held` is its session, when it is in memory already; one read with another
    /// mapping than the one in force is not used, nor one with another logger's channels (#936), of which no
    /// figure is made. Read without the laps the entry lists (#981), only what
    /// belongs to no lap is.
    public static func readWhatIsMissing(
        of entry: inout LogbookEntry, held: TelemetrySession?, through mappings: LogbookMappings,
        tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        guard entry.needsAReading else { return .nothingToDo }
        let reading = mappings.reading(for: entry)
        let usable = held.flatMap { $0.mappingKey == reading.figuresKey && $0.joinedRoles.isEmpty ? $0 : nil }
        let read = usable == nil ? loadTimed(entry, as: reading, tracks: tracks) : nil
        guard var session = usable ?? read?.session else { return .missing }
        if entry.listsLaps(missingFrom: session) { return readWithoutLaps(&entry, of: session) }
        session.lapMarks = entry.lapMarks
        if entry.needsSplitReading { entry.readSplits(of: session) }
        if entry.needsGPSReading { entry.readGPS(of: session) }
        if entry.needsFigureReading { entry.readFigures(of: session) }
        if entry.needsGripReading { entry.readGrip(of: session) }
        // What timed one already in memory is not known here, and is noted another time.
        if let read { entry.note(read.timing, of: read.session) }
        return .read
    }

    /// Puts on the entry what is due of it and belongs to no lap: the top speed, the distance and the GPS.
    /// `session` has none of the laps the entry lists (#981), so their own figures would be read as none:
    /// they stay, and nothing says they were read. `.unreadable` when that is all there was to read.
    static func readWithoutLaps(
        _ entry: inout LogbookEntry, of session: TelemetrySession
    ) -> MappingReadingQueue.Outcome {
        let before = entry
        if entry.needsFigureReading {
            entry.readWholeSessionFigures(of: session)
        } else if entry.needsGPSReading {
            entry.readGPS(of: session)
        }
        return entry == before ? .unreadable : .read
    }

    /// Reads a session until what was read is what the Logbook would read now (#931). `inForce` gives the
    /// entry and the reading in force for it as they are when asked; one changed while the file
    /// was being read has it read again, so whoever waited is never handed the old reading.
    ///
    /// `read` gives the session, and when the laps the entry lists were not found, the lines they were looked
    /// for with (#981): with other `lines` now, one saved or another configuration chosen meanwhile, it is
    /// read again too.
    @MainActor public static func readCurrent(
        inForce: () -> (entry: LogbookEntry, reading: SessionReading),
        lines: (LogbookEntry) -> LapLines = { _ in LapLines() },
        read: (LogbookEntry, SessionReading) async -> (session: TelemetrySession?, tried: LapLines?)
    ) async -> TelemetrySession? {
        while true {
            let (entry, reading) = inForce()
            let read = await read(entry, reading)
            let now = inForce()
            // Or timed another way meanwhile (#934).
            guard now.reading.key == reading.key, now.entry.isTimed(as: .init(entry)) else { continue }
            if let tried = read.tried, tried != lines(now.entry) { continue }
            return read.session
        }
    }

    /// The reading in force for the session whose own file is at `url`, known by its bytes; the file as it is when
    /// the Logbook has no such session. A file kept with a session as another logger's (#841) is not its
    /// own, and nothing of the Logbook's is for it.
    public static func readingInForce(forFileAt url: URL, in logbook: Logbook) -> SessionReading {
        guard let hash = try? LogbookEntry.hash(of: url).hex,
            let entry = logbook.entries().first(where: { $0.file.contentHash == hash })
        else { return .asInTheFile }
        return logbook.mappings().reading(for: entry)
    }
}
