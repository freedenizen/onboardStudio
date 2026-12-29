import Foundation
import ProjectModel
import TelemetryKit

/// Logbook sessions as coaching references (#352): the sessions at the same circuit as the lap
/// being read, the personal best among them, the last visit, and reading one in on demand.
public enum LogbookReferences {
    /// The logbook's key for the session a project is reading.
    public static func circuitKey(for input: Input, session: TelemetrySession, entries: [LogbookEntry]) -> String {
        LogbookDerived.circuitKey(for: input, session: session, entries: entries)
    }

    /// Sessions at `circuitKey` other than the one being read (`ownHash`, when known), newest first.
    public static func sessions(
        at circuitKey: String, in entries: [LogbookEntry], excluding ownHash: String? = nil
    ) -> [LogbookEntry] {
        // Sessions that name no circuit are not at one place (#455): none is a reference for another.
        guard !circuitKey.isEmpty else { return [] }
        return entries.filter {
            LogbookFilter.circuitKey(of: $0) == circuitKey && $0.bestLap != nil && $0.file.contentHash != ownHash
        }
    }

    /// Other cars' sessions that could have shared the track with one that ran over `span`
    /// (seconds since 1970) at `circuitKey` (#574): those that began in the half day before it
    /// ended, the only ones whose logs can overlap it. The session itself — by its bytes or its
    /// path — is not another car.
    public static func sharingTheTrack(
        at circuitKey: String, during span: ClosedRange<Double>, in entries: [LogbookEntry],
        excluding ownHash: String?, path ownPath: String?
    ) -> [LogbookEntry] {
        guard !circuitKey.isEmpty else { return [] }
        return entries.filter { entry in
            guard entry.file.contentHash != ownHash, entry.file.path != ownPath,
                LogbookFilter.circuitKey(of: entry) == circuitKey, let began = entry.date?.timeIntervalSince1970
            else { return false }
            return began > span.lowerBound - 12 * 3600 && began < span.upperBound
        }
    }

    /// The personal best among `candidates` (the quickest complete lap), and the last visit (the
    /// newest dated session); `nil` where there is none.
    public static func personalBest(in candidates: [LogbookEntry]) -> LogbookEntry? {
        candidates.min { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }
    }

    public static func lastVisit(in candidates: [LogbookEntry]) -> LogbookEntry? {
        candidates.filter { $0.date != nil }.max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    /// What another session is to the one being read (#661).
    public enum Standing: Sendable, Equatable {
        /// It holds the quickest lap at the circuit.
        case personalBest
        /// It is the quickest of the others: the session being read holds the personal best itself.
        case nextBest
    }

    /// The quickest of `candidates` and what it is to `own`, the session being read: the personal
    /// best here, unless `own` is quicker — then it is only the next best, and calling it the
    /// personal best says the driver has not just beaten it. With no `own`, the personal best.
    public static func best(
        in candidates: [LogbookEntry], besides own: LogbookEntry?
    ) -> (entry: LogbookEntry, standing: Standing)? {
        guard let best = personalBest(in: candidates), let lap = best.bestLap else { return nil }
        let quicker = own?.bestLap.map { $0 < lap } ?? false
        return (best, quicker ? .nextBest : .personalBest)
    }

    /// The visit before `own`'s: the quickest session of the newest day among `candidates` that is
    /// earlier than the day `own` was driven. A session of the same day is the same visit, not the
    /// last one (#661). With no `own`, or none dated, the newest day there is.
    public static func lastVisit(
        in candidates: [LogbookEntry], before own: LogbookEntry?, calendar: Calendar = .current
    ) -> LogbookEntry? {
        let ownDay = own?.date.map(calendar.startOfDay)
        let earlier = candidates.filter { candidate in
            guard let day = candidate.date.map(calendar.startOfDay) else { return false }
            return ownDay.map { day < $0 } ?? true
        }
        guard let latest = earlier.compactMap({ $0.date.map(calendar.startOfDay) }).max() else { return nil }
        return earlier.filter { $0.date.map(calendar.startOfDay) == latest }
            .min { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }
    }

    /// "Sonoma, 23 Aug 2026, lap 4": how the reading names the reference.
    public static func phrase(for entry: LogbookEntry, lap: Int?) -> String {
        phrase(for: entry, lap: lap, among: [])
    }

    /// As `phrase(for:lap:)`, with the time of day when another of `others` was driven the same
    /// day: in a list, two sessions of one day are otherwise the same words (#661).
    public static func phrase(
        for entry: LogbookEntry, lap: Int?, among others: [LogbookEntry], calendar: Calendar = .current
    ) -> String {
        var parts = [entry.circuitTitle]
        if let date = entry.date {
            let sharesItsDay = others.contains { other in
                other.id != entry.id && other.date.map { calendar.isDate($0, inSameDayAs: date) } == true
            }
            parts.append(date.formatted(date: .abbreviated, time: sharesItsDay ? .shortened : .omitted))
        }
        if let lap = lap ?? entry.bestLapNumber { parts.append("lap \(lap)") }
        return parts.joined(separator: ", ")
    }

    /// "23 Aug 2026 at 10:42 · Miata": a session under its circuit's name in a list of sessions,
    /// with the time it began. Five sessions of one day were five headings of the same words
    /// (#669), as the Compare With menu's entries were (#661).
    public static func heading(for entry: LogbookEntry) -> String {
        [entry.date.map { $0.formatted(date: .abbreviated, time: .shortened) }, entry.car.isEmpty ? nil : entry.car]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The entry's session as everything in the Logbook reads it (#931, #935): through the attribute mapping and
    /// with the processing in force for it, its own, then its car's, then those for all sessions. `nil` when its file is
    /// gone or unreadable.
    public static func load(
        _ entry: LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary?, namingTurns: Bool = true
    ) -> TelemetrySession? {
        load(entry, as: mappings.reading(for: entry), tracks: tracks, namingTurns: namingTurns)
    }

    /// The entry's session, read with the importer that read it first and as `reading` says, whatever is
    /// in force for it: `.asInTheFile` gives the file as the data says it is. `nil` when its file is gone
    /// or unreadable.
    ///
    /// With `tracks`, the session has the turn names its configuration keeps (#549), so its
    /// corners are read and coached by their names as they were when it was entered; without
    /// `namingTurns` it has not.
    ///
    /// And it has the laps the entry lists, timed by what is noted to have timed them and split into the
    /// sectors noted (`LogbookEntry.lapTiming`, #934), wherever the circuit's line is now. For an entry with
    /// nothing noted, of an earlier build, that is found out (#981): `loadTimed`. When nothing times the
    /// laps as the entry has them the session comes without laps (`LogbookEntry.listsLaps(missingFrom:)`),
    /// rather than with others than the Logbook shows. `tracks` has no default, so no reader leaves the line
    /// out by not knowing of it; `nil` is for one that reads nothing of the laps, and finds only what the file
    /// and the note give.
    ///
    /// With `reading`'s other loggers, it has their channels beside its own (`joinLoggers(of:to:)`, #936). What reads
    /// the figures the Logbook keeps, and every video, comes by `loadTimed` or `loadForVideo` and has not.
    public static func load(
        _ entry: LogbookEntry, as reading: SessionReading, tracks: TrackLibrary?, namingTurns: Bool = true
    ) -> TelemetrySession? {
        guard var session = loadTimed(entry, as: reading, tracks: tracks, namingTurns: namingTurns)?.session else {
            return nil
        }
        joinLoggers(of: reading, to: &session)
        return session
    }

    /// The entry's session as a video that is read against one of its laps reads it: without the circuit's
    /// line (#981), as it always has been, so that a saved video draws what it drew. A video that follows
    /// the Logbook's mapping has the session's mapping and not the line; one that follows its laps does not
    /// come here (`LogbookLap`, #994). `reading` is what is in force for the session, of the mapping (#933) and of how
    /// its data is worked on (#935), as far as the video's data follows the Logbook's (`LogbookLapReading`); that of
    /// every other video is `.asInTheFile`.
    ///
    /// `numberedChannels` reads an archive's channels as a project saved before #921 does
    /// (`DataInputSettings.legacyNumberedChannels`), for what such a project draws.
    static func loadForVideo(
        _ entry: LogbookEntry, as reading: SessionReading, numberedChannels: Bool
    ) -> TelemetrySession? {
        guard let url = entry.resolveFile() else { return nil }
        var settings = entry.readingSettings(reading)
        // Nor by what is noted to have timed it (#934), for the same reason.
        (settings.lapLine, settings.sectors) = (entry.runLines?.start, SectorSpec())
        settings.legacyNumberedChannels = numberedChannels
        return try? ProjectCompiler.importData(at: url, settings: settings)
    }

    /// The start/finish lines that may have timed the entry's laps: the one noted to have (#934), and none
    /// where that is noted to be the file. An entry of an earlier build does not say (#981): the circuit's,
    /// by which a file was timed when it was added, and its configuration's.
    public static func lapLines(for entry: LogbookEntry, in tracks: TrackLibrary) -> LapLines {
        lapLines(for: [entry], in: tracks)[entry.id] ?? LapLines()
    }

    /// Those of each of `entries`, by its id. Each definition is read from its file once, however many
    /// sessions are at the circuit.
    public static func lapLines(for entries: [LogbookEntry], in tracks: TrackLibrary) -> [UUID: LapLines] {
        lapLines(for: entries) { tracks.definition(id: $0)?.startFinish }
    }

    /// The same, `kept` giving the line kept under a circuit's key.
    static func lapLines(for entries: [LogbookEntry], kept: (String) -> LapLineSpec?) -> [UUID: LapLines] {
        var read: [String: LapLineSpec?] = [:]
        func line(under key: String) -> LapLineSpec? {
            if let known = read[key] { return known }
            let line = kept(key)
            read[key] = .some(line)
            return line
        }
        return Dictionary(
            entries.map { entry in
                if let timing = entry.lapTiming { return (entry.id, LapLines(own: timing.line)) }
                guard let circuitID = entry.circuitID else { return (entry.id, LapLines()) }
                let own = line(under: LogbookFilter.circuitKey(of: entry))
                return (
                    entry.id, LapLines(own: own, circuit: entry.configuration == nil ? nil : line(under: circuitID))
                )
            }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether some of the entry's figures are to be read again (`readFiguresAgain`).
    public static func figuresAreDue(of entry: LogbookEntry, in tracks: TrackLibrary) -> Bool {
        entry.needsReadingAgain || entry.gripNamesOtherTurns(than: definition(for: entry, in: tracks))
    }

    /// The definition of the entry's configuration, whose turns `load` reads it with; `nil` for a
    /// session at no known circuit, or one the library has nothing for.
    public static func definition(for entry: LogbookEntry, in tracks: TrackLibrary) -> TrackDefinition? {
        guard entry.circuitID != nil else { return nil }
        return tracks.definition(id: LogbookFilter.circuitKey(of: entry))
    }

    /// The entries whose Grip row names its corners by turns other than their circuit's now
    /// (#907), each with the key of the circuit's turns. Each configuration's definition is read
    /// once.
    public static func gripNamingOtherTurns(in entries: [LogbookEntry], tracks: TrackLibrary) -> [UUID: String] {
        var definitions: [String: TrackDefinition?] = [:]
        var result: [UUID: String] = [:]
        for entry in entries where entry.grip?.bestLap != nil {
            let key = LogbookFilter.circuitKey(of: entry)
            if definitions[key] == nil { definitions[key] = .some(definition(for: entry, in: tracks)) }
            let current = definitions[key].flatMap { $0 }
            if entry.gripNamesOtherTurns(than: current) { result[entry.id] = current?.turnsKey ?? "" }
        }
        return result
    }

    /// Reads the file of an entry again, on the entry alone, when it was read before a correction to its
    /// laps (#498): what the laps come to now — the laps, the best, optimal and fastest rolling lap, the
    /// best lap's corners — leaving everything the driver wrote. `.missing` when its file could not be
    /// found or read, `.unreadable` when it was read without the laps the entry lists (#981), which then
    /// stay. Written by `LogbookFigureWriter`, with the laps.
    public static func readLapsAgain(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        guard entry.needsLapReading else { return .nothingToDo }
        guard let (session, timing) = loadTimed(entry, through: mappings, tracks: tracks) else { return .missing }
        guard !entry.listsLaps(missingFrom: session) else { return .unreadable }
        entry.readLaps(of: session)
        entry.note(timing, of: session)
        return .read
    }

    /// Reads the file of an entry again, on the entry alone, when its top speed, distance and lap speeds
    /// were read before they left out the stretches the GPS cannot be trusted in (#753), or its grip was
    /// learned before each lap's recorded G was checked against the GPS (#828). Laps, times and
    /// everything the driver wrote are left alone. `.missing` when its file could not be found or read.
    ///
    /// With `tracks` it is read with its configuration's turns, as at import, and one whose Grip row
    /// names its corners by other turns than those (#907) has its grip read again too. Read without the
    /// laps the entry lists (#981), the laps' speeds, their sectors and the grip stay as they are, still
    /// to be read again.
    public static func readFiguresAgain(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        let namesOtherTurns =
            tracks.map { entry.gripNamesOtherTurns(than: definition(for: entry, in: $0)) } ?? false
        guard entry.needsReadingAgain || namesOtherTurns else { return .nothingToDo }
        guard var (session, timing) = loadTimed(entry, through: mappings, tracks: tracks) else { return .missing }
        if entry.listsLaps(missingFrom: session) { return readWithoutLaps(&entry, of: session) }
        session.lapMarks = entry.lapMarks
        if entry.needsFigureReading { entry.readFigures(of: session) }
        if entry.needsGripReading || namesOtherTurns { entry.readGrip(of: session) }
        entry.note(timing, of: session)
        return .read
    }

    /// The reference lap's profile: `lap` of the entry's session, else its best lap.
    public static func profile(of entry: LogbookEntry, lap: Int?, session: TelemetrySession) -> LapProfile? {
        let number = lap ?? entry.bestLapNumber
        guard
            let chosen = session.laps.first(where: { $0.number == number && $0.isComplete })
                ?? LapDeltas.sessionBest(in: session)
        else { return nil }
        return LapProfile(lap: chosen, in: session)
    }

    /// The best lap of the entry in `session`, which is its file as a video reads it (`loadForVideo`): of the
    /// laps that reading has. The number the entry gives its best lap by is of the laps the entry lists, so it
    /// counts only while those are the file's. Timed by a line since (#934), the file's lap 4 may be the
    /// entry's lap 5: the best is then found among the file's laps, without those left out, which are kept by
    /// moment. It is the lap a saved video drew before.
    static func bestLapForVideo(of entry: LogbookEntry, in session: TelemetrySession) -> Lap? {
        guard entry.lapTiming?.line != nil else {
            return session.laps.first { $0.number == entry.bestLapNumber } ?? LapDeltas.sessionBest(in: session)
        }
        let best = BestLapMarks.bestLapNumber(of: session, lapMarks: entry.lapMarks)
        return session.laps.first { $0.number == best } ?? LapDeltas.sessionBest(in: session)
    }

    /// The lap a video is read against, of `session` as `loadForVideo` reads it: `lap` of the file's laps, else
    /// the best of them.
    static func lapForVideo(_ lap: Int?, of entry: LogbookEntry, in session: TelemetrySession) -> Lap? {
        let chosen = lap.map { number in session.laps.first { $0.number == number } }
        return (chosen ?? bestLapForVideo(of: entry, in: session)).flatMap { $0.isComplete ? $0 : nil }
            ?? LapDeltas.sessionBest(in: session)
    }

    /// The reference a session is coached against when `lap` is picked in a video: a lap of the file's by its
    /// number, or no number for the best of a session whose laps are timed by a line, as those are not the laps
    /// a video reads.
    public static func bestLapToKeep(of entry: LogbookEntry, inVideo: Bool) -> Int? {
        inVideo && entry.lapTiming?.line != nil ? nil : entry.bestLapNumber
    }
}
