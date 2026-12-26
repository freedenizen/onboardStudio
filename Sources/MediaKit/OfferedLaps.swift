import Foundation
import ProjectModel
import TelemetryKit

/// The laps of one session that the Analysis and Replay windows offer, and which of them stay chosen when the
/// session is timed another way (#934): lap 4 is then another lap, or none.
public struct OfferedLaps: Sendable, Equatable {
    public struct Lap: Sendable, Equatable {
        public var number: Int
        public var seconds: Double?
        /// When it was driven, for laps read from the file.
        var start: Double?
    }

    public private(set) var laps: [Lap]

    /// The whole laps of a session as read, without those that are only part of one.
    public init(of session: TelemetrySession) {
        laps = Self.wholeLaps(of: session).map { Lap(number: $0.number, seconds: $0.duration, start: $0.start) }
    }

    /// Those the Logbook lists, before the file is read.
    public init(of entry: LogbookEntry) {
        laps = entry.laps.filter(\.isComplete).map { Lap(number: $0.number, seconds: $0.seconds) }
    }

    public static func wholeLaps(of session: TelemetrySession) -> [TelemetryKit.Lap] {
        LapDeltas.demotingShortLaps(session.laps, distance: session[.distance])
            .filter { $0.isComplete && $0.end != nil }
    }

    /// How far apart the same crossing may be read twice, seconds.
    static let tolerance = 0.05

    /// The number that `old`'s lap `number` has here: that of the lap driven at the same time. `nil` when no lap
    /// here is that one.
    func number(ofLap number: Int, in old: OfferedLaps) -> Int? {
        guard let lap = old.laps.first(where: { $0.number == number }), let start = lap.start,
            let seconds = lap.seconds
        else { return nil }
        return laps.first {
            abs(($0.start ?? .infinity) - start) < Self.tolerance
                && abs(($0.seconds ?? .infinity) - seconds) < Self.tolerance
        }?.number
    }

    /// How a lap of `session` is named among all that are chosen.
    public static func id(_ session: String, lap number: Int) -> String { "\(session)#\(number)" }

    /// `chosen`, of several sessions and in order, now that `session` has these laps and not `old`'s. A lap still
    /// there stays chosen by the number it has now. The others give way to the session's quickest laps, as a
    /// window opened now would begin with, each in the place of one that is gone.
    public func chosen(_ chosen: [String], of session: String, before old: OfferedLaps) -> [String] {
        let prefix = session + "#"
        var kept: [String: String] = [:]
        for id in chosen where id.hasPrefix(prefix) {
            guard let number = Int(id.dropFirst(prefix.count)), let now = self.number(ofLap: number, in: old) else {
                continue
            }
            kept[id] = Self.id(session, lap: now)
        }
        var quickest = laps.sorted { ($0.seconds ?? .infinity) < ($1.seconds ?? .infinity) }
            .map { Self.id(session, lap: $0.number) }
            .filter { !kept.values.contains($0) }[...]
        return chosen.compactMap { id in id.hasPrefix(prefix) ? kept[id] ?? quickest.popFirst() : id }
    }
}
