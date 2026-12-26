import Foundation
import TelemetryKit

/// The sessions a step of the Logbook's Undo timed another way, or split into other sectors, as each was before
/// and after (#934). They are read one by one while the driver goes on working, so taking them back puts back what
/// was read of their files and leaves what the driver has written since.
public struct RetimedSessions: Sendable, Equatable {
    private var pairs: [UUID: Pair] = [:]

    private struct Pair: Sendable, Equatable {
        var before: LogbookEntry
        var after: LogbookEntry
    }

    public init() {}

    public var isEmpty: Bool { pairs.isEmpty }
    public var ids: Set<UUID> { Set(pairs.keys) }

    /// Session `after` was `before` until this step wrote it. One written twice was first what it was first.
    public mutating func note(_ before: LogbookEntry, _ after: LogbookEntry) {
        pairs[after.id] = Pair(before: pairs[after.id]?.before ?? before, after: after)
    }

    /// What another part of the step wrote, after what is here.
    public mutating func add(_ other: RetimedSessions) {
        for pair in other.pairs.values { note(pair.before, pair.after) }
    }

    /// Session `id` as this step left it.
    public func made(_ id: UUID) -> LogbookEntry? { pairs[id]?.after }

    /// Those it split another way and left as they were in all else. One coached on a lap of a session that the line
    /// timed is not: it forgot that lap with the line.
    public var onlySplit: Set<UUID> {
        Set(
            pairs.values.filter { pair in
                guard var timing = pair.before.lapTiming, timing != pair.after.lapTiming else { return false }
                timing.sectors = pair.after.lapTiming?.sectors
                return timing == pair.after.lapTiming && pair.before.coaching == pair.after.coaching
            }.map(\.after.id))
    }

    /// Without the sessions `ids`, as if it had not written them.
    public func leaving(out ids: Set<UUID>) -> RetimedSessions {
        var result = self
        for id in ids { result.pairs[id] = nil }
        return result
    }

    /// The other way round: what putting them forward again puts back.
    public var reversed: RetimedSessions {
        var result = self
        for (id, pair) in pairs { result.pairs[id] = Pair(before: pair.after, after: pair.before) }
        return result
    }

    /// How many had a best lap and have another now.
    public var bestsChanged: Int {
        pairs.values.count { pair in
            pair.before.bestLap.map { !CircuitTimingActivity.areAlike($0, pair.after.bestLap) } ?? false
        }
    }

    /// `entry` as it is now with what this step wrote taken back; `nil` where nothing of it is there any more,
    /// or it was timed yet another way since. Laps this step timed go back whatever sectors they were split into
    /// since: its sectors are then those from before, and are to be read again.
    public func takingBack(_ entry: LogbookEntry) -> LogbookEntry? {
        guard let pair = pairs[entry.id] else { return nil }
        var result = entry
        let after = LogbookEntry.LapsRead(pair.after)
        let isRetimed = !pair.before.hasSameLaps(as: after)
        if pair.before.lapTiming != pair.after.lapTiming,
            entry.isTimed(as: after) || (isRetimed && entry.hasSameLaps(as: after))
        {
            result = entry.takingLaps(from: pair.before)
        }
        // Not given laps by the line, it is as if that had not been tried.
        if entry.circuitLineTried == pair.after.circuitLineTried {
            result.circuitLineTried = pair.before.circuitLineTried
        }
        // The lap it was coached on, by number, was forgotten with the laps; one chosen since stays.
        result.coaching = entry.coaching == pair.after.coaching ? pair.before.coaching : entry.coaching
        if entry.modified == pair.after.modified { result.modified = pair.before.modified }
        return result == entry ? nil : result
    }
}

extension LogbookEntry {
    /// Puts the times of its laps' sectors and the optimal lap on it, from `session`, its file read with the laps
    /// it lists and split another way (#934). Nothing else changes: not the laps, not their speeds.
    public mutating func readSectors(of session: TelemetrySession) {
        var session = session
        session.lapMarks = lapMarks
        let times = sectorTimes(in: session)
        for index in laps.indices { laps[index].sectors = times[index] }
        let stats = SessionStats(session: session)
        optimalLap = stats.optimalLap
        optimalSources = stats.optimalSources
    }
}
