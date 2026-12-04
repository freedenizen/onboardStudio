import Foundation

/// The headline numbers of a session, or of one lap of it, for a stat card (#151): what a
/// shareable clip of a track day leads with.
public struct SessionStats: Sendable, Equatable {
    /// A lap and its time.
    public struct LapTime: Sendable, Equatable {
        public let number: Int
        public let seconds: Double
    }

    /// The quickest complete lap of the session that counts (#554).
    public let bestLap: LapTime?
    /// The lap the stats are for, when they are for one lap rather than the session.
    public let lap: LapTime?
    /// Seconds the lap was behind (+) the session's best; zero on the best lap itself.
    public let deltaToBest: Double?
    /// The highest speed, in the speed channel's own unit (m/s), over the session or the lap.
    public let topSpeed: Double?
    /// The best sectors of the laps that count spliced into one lap, when the session has sectors.
    public let optimalLap: Double?
    /// The laps `optimalLap` is spliced from, in lap order; empty without one.
    public let optimalSources: [Int]
    /// How many complete laps the session has.
    public let completeLaps: Int

    /// The whole session.
    public init(session: TelemetrySession) {
        self.init(session: session, leavingOut: [])
    }

    /// The whole session, its top speed read without the readings inside `stretches` (#780), as
    /// a Stat Card in a project made since schema 10 reads it. With none, exactly
    /// `init(session:)`.
    public init(session: TelemetrySession, leavingOut stretches: [GPSQuality.Gap]) {
        let complete = session.laps.filter(\.isComplete)
        bestLap = Self.best(of: complete.counting(in: session))
        lap = nil
        deltaToBest = nil
        topSpeed = Self.topSpeed(of: session, leavingOut: stretches)
        let sectors = session.countedSectors
        optimalLap = sectors?.theoreticalLapTime
        optimalSources = sectors?.optimalSources ?? []
        completeLaps = complete.count
    }

    /// One lap of the session: its time, its top speed and how it compares with the best.
    public init(lap: Lap, in session: TelemetrySession) {
        self.init(lap: lap, in: session, leavingOut: [])
    }

    /// One lap, its top speed read without the readings inside `stretches` (#780). With none,
    /// exactly `init(lap:in:)`.
    public init(lap: Lap, in session: TelemetrySession, leavingOut stretches: [GPSQuality.Gap]) {
        let complete = session.laps.filter(\.isComplete)
        let best = Self.best(of: complete.counting(in: session))
        bestLap = best
        self.lap = lap.isComplete ? lap.duration.map { LapTime(number: lap.number, seconds: $0) } : nil
        deltaToBest = zip2(self.lap?.seconds, best?.seconds).map { $0 - $1 }
        let end = lap.end ?? session.timeRange?.upperBound ?? lap.start
        topSpeed = session[.speed].flatMap { channel in
            var outside = StretchCursor(stretches)
            return zip(channel.times, channel.values).filter { $0.0 >= lap.start && $0.0 <= end }
                .filter { !outside.covers($0.0) }.map(\.1).max()
        }
        let sectors = session.countedSectors
        optimalLap = sectors?.theoreticalLapTime
        optimalSources = sectors?.optimalSources ?? []
        completeLaps = complete.count
    }

    /// The slowest and fastest each lap went (#557), by lap number, in the speed channel's own
    /// unit (m/s). A lap still running when the file ends is read to its end; a lap with no speed
    /// sample is left out.
    public static func speedRanges(of laps: [Lap], in session: TelemetrySession) -> [Int: ClosedRange<Double>] {
        speedRanges(of: laps, in: session, leavingOut: [])
    }

    /// The same, without the readings inside `stretches` (#753): a lap wholly inside them has no
    /// range. With none, exactly what `speedRanges(of:in:)` gives.
    public static func speedRanges(
        of laps: [Lap], in session: TelemetrySession, leavingOut stretches: [GPSQuality.Gap]
    ) -> [Int: ClosedRange<Double>] {
        guard let speed = session[.speed], let last = session.timeRange?.upperBound ?? speed.lastTime else {
            return [:]
        }
        var ranges: [Int: ClosedRange<Double>] = [:]
        for lap in laps {
            let end = lap.end ?? last
            var index = speed.times.firstIndex(atOrAfter: lap.start)
            var slowest = Double.infinity
            var fastest = -Double.infinity
            var outside = StretchCursor(stretches)
            while index < speed.count, speed.times[index] <= end {
                let value = speed.values[index]
                if value.isFinite, !outside.covers(speed.times[index]) {
                    slowest = min(slowest, value)
                    fastest = max(fastest, value)
                }
                index += 1
            }
            if slowest <= fastest { ranges[lap.number] = slowest...fastest }
        }
        return ranges
    }

    /// The session's top speed as the Logbook reads it (#753): the highest reading outside
    /// `stretches`, in m/s. With none, exactly what `SessionStats(session:)` gives — a Stat Card
    /// in a project saved before schema 10 reads that one, and goes on showing the number it
    /// showed (#780).
    public static func topSpeed(of session: TelemetrySession, leavingOut stretches: [GPSQuality.Gap]) -> Double? {
        guard let speed = session[.speed] else { return nil }
        guard !stretches.isEmpty else { return speed.maxValue }
        var outside = StretchCursor(stretches)
        var top: Double?
        for (time, value) in zip(speed.times, speed.values) where value.isFinite && !outside.covers(time) {
            top = max(top ?? value, value)
        }
        return top
    }

    private static func best(of laps: [Lap]) -> LapTime? {
        laps.compactMap { lap in lap.duration.map { LapTime(number: lap.number, seconds: $0) } }
            .min { $0.seconds < $1.seconds }
    }
}

/// Whether each of a run of times, in order, falls inside one of `stretches`: one pass over both.
struct StretchCursor {
    private let stretches: [GPSQuality.Gap]
    private var index = 0

    init(_ stretches: [GPSQuality.Gap]) { self.stretches = stretches }

    /// `time` must not be earlier than the one asked before.
    mutating func covers(_ time: Double) -> Bool {
        while index < stretches.count, stretches[index].end < time { index += 1 }
        return index < stretches.count && stretches[index].start <= time
    }
}

private func zip2<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
