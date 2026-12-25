import Foundation
import ProjectModel

/// Which session of the Logbook a lap drawn in a video was read from, and through which attribute mapping
/// (#933). Kept beside the lap, so a compile knows when the one it has is no longer the one it would read:
/// the mapping is the Logbook's, and nothing in the video changes with it.
///
/// Only a data input that follows the Logbook's mapping has one. A lap set against any other is read with no
/// mapping, as every video drew it before schema 20, and `nil` stands for that.
struct LogbookLapReading: Hashable, Sendable {
    var entryID: UUID
    /// The chain in force for the session, its own car's included, which need not be the video's.
    var mapping: AttributeMappingTable

    init?(
        of entry: LogbookEntry, for input: Input, in logbook: Logbook, allSessions: AttributeMappingTable
    ) {
        guard input.dataSettings?.logbookMapping != nil else { return nil }
        entryID = entry.id
        mapping = logbook.mappings(allSessions: allSessions).inForce(for: entry)
    }

    /// The same when both read the same lap out of the file, whatever unit it is shown in.
    static func == (one: LogbookLapReading, other: LogbookLapReading) -> Bool {
        one.entryID == other.entryID && one.mapping.readingKey == other.mapping.readingKey
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(entryID)
        hasher.combine(mapping.readingKey)
    }
}

extension ProjectCompiler.LoadedProject {
    /// The sessions of the Logbook this video draws a lap of through their attribute mapping, each with the
    /// key of the one it was read with. When another is in force the video is to be compiled again, which
    /// reads the lap again (#933).
    public var logbookLapKeys: [UUID: String] {
        let readings = Array(coachingReadings.values) + Array(personalBestReadings.values)
        return Dictionary(readings.map { ($0.entryID, $0.mapping.readingKey) }) { first, _ in first }
    }

    /// The sessions a lap set against `id` is drawn from, which would be read another way if that file followed
    /// the Logbook's mapping: it is read with none now. `inForce` gives the mappings a session might have then.
    ///
    /// Not a session whose laps are its circuit's line's (#981): a video does not find them with any mapping.
    public func lapsReadAnew(ifFollows id: InputID, inForce: (UUID) -> [AttributeMappingTable]) -> Set<UUID> {
        guard let settings = project.input(id)?.dataSettings, settings.logbookMapping == nil else { return [] }
        let reference = coaching[id] == nil ? nil : coachingHolders[id]
        let sessions = Set([personalBestHolders[id], reference].compactMap(\.self))
        let none = AttributeMappingTable().readingKey
        return sessions.filter { inForce($0).contains { $0.readingKey != none } }
    }
}
