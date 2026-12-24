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

    /// The entry's session as everything in the Logbook reads it (#931): through the attribute mapping
    /// in force for it, its own, then its car's, then the one for all sessions. `nil` when its file is
    /// gone or unreadable.
    public static func load(
        _ entry: LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> TelemetrySession? {
        load(entry, mapping: mappings.inForce(for: entry), tracks: tracks)
    }

    /// The entry's session, read with the importer that read it first and with `mapping`, whatever is
    /// in force for it: an empty one gives the file as the data says it is. `nil` when its file is gone
    /// or unreadable.
    ///
    /// With `tracks`, the session has the turn names its configuration keeps (#549), so its
    /// corners are read and coached by their names as they were when it was entered.
    ///
    /// `numberedChannels` reads an archive's channels as a project saved before #921 does
    /// (`DataInputSettings.legacyNumberedChannels`), for what such a project draws.
    public static func load(
        _ entry: LogbookEntry, mapping: AttributeMappingTable, tracks: TrackLibrary? = nil,
        numberedChannels: Bool = false
    ) -> TelemetrySession? {
        guard let url = entry.resolveFile() else { return nil }
        var settings = entry.readingSettings(mapping: mapping)
        settings.legacyNumberedChannels = numberedChannels
        if let tracks, let definition = definition(for: entry, in: tracks) {
            settings.turnNames = definition.turnNames
            settings.turnsSetByHand = definition.turnsSetByHand
            settings.cornerLabels = definition.cornerLabels
        }
        return try? ProjectCompiler.importData(at: url, settings: settings)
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

    /// Reads again the files of the entries that were read before a correction to their laps
    /// (#498), and writes what the laps come to now — the laps, the best, optimal and fastest
    /// rolling lap, the best lap's corners — leaving everything the driver wrote. Returns the ids
    /// of those whose file could not be found or read; they are left as they were.
    ///
    /// `mappings` is the Logbook's as it is now unless a test hands its own.
    public static func readLapsAgain(
        of ids: [UUID], in logbook: Logbook, through mappings: LogbookMappings? = nil
    ) -> [UUID] {
        let mappings = mappings ?? logbook.mappings()
        var unread: [UUID] = []
        for id in ids {
            guard var entry = logbook.entry(id: id), entry.needsLapReading else { continue }
            guard let session = load(entry, through: mappings) else {
                unread.append(id)
                continue
            }
            entry.readLaps(of: session)
            try? logbook.save(entry)
        }
        return unread
    }

    /// Reads again the files of the entries whose top speed, distance and lap speeds were read
    /// before they left out the stretches the GPS cannot be trusted in (#753), or whose grip was
    /// learned before each lap's recorded G was checked against the GPS (#828), and writes what
    /// they come to now. Laps, times and everything the driver wrote are left alone; each entry
    /// is fetched again just before it is written, so an edit made while its file was read is
    /// kept. Returns the ids of those whose file could not be found or read: they keep what they
    /// have.
    ///
    /// With `tracks`, each is read with its configuration's turns, as at import, and one whose
    /// Grip row names its corners by other turns than those (#907) has its grip read again too.
    ///
    /// `mappings` is the Logbook's as it is now unless a test hands its own.
    public static func readFiguresAgain(
        of ids: [UUID], in logbook: Logbook, tracks: TrackLibrary? = nil, through mappings: LogbookMappings? = nil
    ) -> [UUID] {
        let mappings = mappings ?? logbook.mappings()
        var unread: [UUID] = []
        for id in ids {
            guard let entry = logbook.entry(id: id) else { continue }
            let definition = tracks.flatMap { Self.definition(for: entry, in: $0) }
            func due(_ entry: LogbookEntry) -> Bool {
                entry.needsReadingAgain || (tracks != nil && entry.gripNamesOtherTurns(than: definition))
            }
            guard due(entry) else { continue }
            guard let session = load(entry, through: mappings, tracks: tracks) else {
                unread.append(id)
                continue
            }
            guard var latest = logbook.entry(id: id), due(latest) else { continue }
            if latest.needsFigureReading { latest.readFigures(of: session) }
            if latest.needsGripReading || (tracks != nil && latest.gripNamesOtherTurns(than: definition)) {
                latest.readGrip(of: session)
            }
            try? logbook.save(latest)
        }
        return unread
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
}
