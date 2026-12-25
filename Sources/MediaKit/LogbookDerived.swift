import Foundation
import ProjectModel
import TelemetryKit

/// What a compile reads from the logbook (#351): the text keys `{pb}`, `{pbDate}`, `{pbCar}`,
/// `{visits}` and `{trackDays}` (#433) for the circuit the project's data is at, and the personal-best lap's profile for a
/// timer measuring against it. Read only when the project asks (`usesLogbookKeys`,
/// `needsPersonalBest`), so a project that does not pays nothing.
public enum LogbookDerived {
    struct Result: Sendable {
        var details: [String: String] = [:]
        var personalBests: [InputID: LapProfile] = [:]
        /// How each of them was read, for an input that follows the Logbook's mapping (#933).
        var readings: [InputID: LogbookLapReading] = [:]
        /// The session with the best lap of each input it has been looked for, when the file read for the
        /// video has laps: whether one could be drawn is up to the mapping.
        var holders: [InputID: UUID] = [:]
    }

    /// The key the logbook files a session under, for a data input: the one of the logbook entry
    /// the input was entered as — which is where a circuit named afterwards is kept (#455) — else
    /// the circuit the project recorded, else the one the session looks like, else the file's
    /// track name. Empty when none of them names a circuit: a file's name is not one.
    public static func circuitKey(for input: Input, session: TelemetrySession, entries: [LogbookEntry]) -> String {
        if let id = input.dataSettings?.logbookEntryID, let entry = entries.first(where: { $0.id == id }) {
            let key = LogbookFilter.circuitKey(of: entry)
            if !key.isEmpty { return key }
        }
        if let recorded = input.dataSettings?.circuitID { return recorded }
        if let match = CircuitCatalog.identify(session) { return match.circuit.id }
        return session.info.trackName?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    static func make(
        for loaded: ProjectCompiler.LoadedProject, logbook: Logbook, previous: ProjectCompiler.LoadedProject?
    ) -> Result {
        let (project, sessions) = (loaded.project, loaded.sessions)
        var result = Result()
        let entries = logbook.entries()
        guard let input = project.dataInputs.first(where: { sessions[$0.id] != nil }), let session = sessions[input.id]
        else { return result }
        let url = loaded.location.resolve(input.source)
        let key = circuitKey(for: input, session: session, entries: entries)
        let car = project.details.car
        if project.usesLogbookKeys {
            result.details = PersonalBests.detailKeys(in: entries, circuitKey: key, car: car)
        }
        guard project.needsPersonalBest else { return result }
        let best =
            PersonalBests.best(in: entries, circuitKey: key, car: car.isEmpty ? nil : car)
            ?? PersonalBests.best(in: entries, circuitKey: key)
        let holder = best.flatMap { best in entries.first { $0.id == best.entryID } }
        let reading = holder.flatMap {
            LogbookLapReading(of: $0, for: input, in: logbook, allSessions: loaded.globalAttributeMappings)
        }
        if let previous, previous.project.details.car == car, previous.project.input(input.id) == input,
            previous.personalBestReadings[input.id] == reading, let cached = previous.personalBests[input.id]
        {
            result.personalBests[input.id] = cached
            result.readings[input.id] = reading
            result.holders[input.id] = previous.personalBestHolders[input.id]
            return result
        }
        guard let best, let entry = holder else { return result }
        // The personal best is this very session: the session best already measures it.
        if let own = try? LogbookEntry.hash(of: url).hex, own == entry.file.contentHash { return result }
        // As the project reads its own data: one saved before an archive's channels had names draws
        // the personal best without them, as it did (#921).
        // And without the Logbook's attribute mapping, as every video drew it, unless the input follows
        // that: then the best lap is read through its own session's chain, as the Logbook reads it (#933).
        // Never with its circuit's line, which no video had (#981).
        guard
            let other = LogbookReferences.loadForVideo(
                entry, mapping: reading?.mapping ?? AttributeMappingTable(),
                numberedChannels: input.dataSettings?.legacyNumberedChannels ?? false),
            !other.laps.isEmpty
        else { return result }
        // Though this mapping may give no distance to draw its laps by: another may.
        result.holders[input.id] = entry.id
        guard
            let lap = other.laps.first(where: { $0.number == best.lapNumber }) ?? LapDeltas.sessionBest(in: other),
            let profile = LapProfile(lap: lap, in: other)
        else { return result }
        result.personalBests[input.id] = profile
        result.readings[input.id] = reading
        return result
    }
}
