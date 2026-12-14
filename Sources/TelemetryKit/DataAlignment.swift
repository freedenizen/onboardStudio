import Foundation

/// A second logger lined up with the first by what both recorded (#562): an ECU log with RPM and
/// pressures but no GPS, whose clock seldom agrees with the GPS logger's, slid along until a channel
/// they share — RPM above all — reads the same in both.
public enum DataAlignment {
    /// The channels tried, in order: the ones that change most and mean the same in any logger.
    public static let preferredRoles: [ChannelRole] = [
        .rpm, .speed, .throttle, .longitudinalG, .lateralG, .brake, .gear,
    ]

    /// The least the two files must share at a match, in seconds, for it to be trusted (#842).
    ///
    /// Pearson correlation scores the shape of the overlap, and a short overlap has too little shape
    /// to tell placements apart: a second or two of revs is one rise or one fall, which lies over any
    /// other rise or fall at a score near 1. Twenty seconds is the width `SignalCorrelation` already
    /// gives one correlation peak of a speed-like channel (`rivalDistance`) — below it no rival
    /// placement can even be tried, so a match has nothing to beat — and it holds several gear
    /// changes or a whole standing start, so a real short log still lines up.
    public static let defaultMinimumOverlap: Double = 20

    /// How placements are weighed against each other (#842): by the correlation they surely reach
    /// for the data behind them, not the raw correlation. Every placement sharing 20 s is tried, and
    /// over two long logs of the same laps a short one at the edge — a lap or eight away, where a
    /// lucky stretch reads alike — can beat the true placement's raw score by a hair. Counted as one
    /// independent reading every 2 s (a driver's quickest swings of revs: a gear change, a corner)
    /// and two standard errors down, a long overlap at 0.9 beats a short one at 0.95, while a true
    /// overlap of a minute still beats a placement a lap away over ten.
    public static let defaultRanking = SignalCorrelation.Ranking.lowerBound(confidence: 2, independentEvery: 2)

    public struct Result: Sendable, Equatable {
        /// Seconds to add to a time in the other file to reach the same moment in the reference.
        public let offset: Double
        public let role: ChannelRole
        /// Pearson correlation at the match, −1…1.
        public let score: Double
        /// How far the match stands out from the next best, 0…1.
        public let prominence: Double
        /// Whether a placement far from the match was tried at all; without one, `prominence`
        /// says nothing.
        public let hasRival: Bool
        /// Seconds of `role` the two files shared at the match: what `score` rests on.
        public let overlap: Double
        /// The overlap this match was held to (`defaultMinimumOverlap` unless asked otherwise).
        public let minimumOverlap: Double
        /// Seconds from the reference's first sample to the other file's, once lined up: where the
        /// other now begins against the reference, whatever clock either file keeps.
        public let begins: Double

        /// Whether the files shared enough of `role` for the score to mean anything.
        public var hasEnoughOverlap: Bool { overlap >= minimumOverlap - 1e-9 }

        /// A match good enough to trust: enough data shared, and a strong correlation on its own or
        /// a moderate one that clearly beats every other placement, since lap after lap of the same
        /// revs makes a placement one lap away score almost as well. (Motion sync, which slides a
        /// video along a whole session that may not be its own, also asks a strong one to stand
        /// clear of its rival: `MotionSync.Suggestion.isConvincing`, #860.)
        public var isConfident: Bool {
            hasEnoughOverlap && (score >= 0.8 || (score >= 0.5 && hasRival && prominence >= 0.25))
        }
    }

    /// What a channel must look like for a file to be placed by it (#842), judged from its readings
    /// and never its name: a channel that barely changes, only counts up, or steps between a few
    /// states matches anywhere.
    public struct ChannelTest: Sendable, Equatable {
        /// This many different readings or fewer and the channel is a status — a GPS fix type, a
        /// satellite count — whose few steps lie a long way apart. The roles in `preferredRoles`
        /// are spared: a gear or a brake switch holds few values but steps when the driver acts.
        public var maximumStatusValues: Int
        /// This share of the channel's changes or more going one way and it is a counter or a
        /// clock: it reads alike wherever it is slid to.
        public var monotoneShare: Double

        public init(maximumStatusValues: Int = 16, monotoneShare: Double = 0.98) {
            self.maximumStatusValues = maximumStatusValues
            self.monotoneShare = monotoneShare
        }
    }

    /// Whether `channel` could place a file: it changes, both ways, and (unless its role is one of
    /// `preferredRoles`) holds more than a handful of values.
    public static func canPlace(_ channel: Channel, test: ChannelTest = ChannelTest()) -> Bool {
        var rises = 0
        var falls = 0
        var previous: Double?
        for value in channel.values where value.isFinite {
            if let previous {
                if value > previous { rises += 1 } else if value < previous { falls += 1 }
            }
            previous = value
        }
        let changes = rises + falls
        guard changes > 0, Double(max(rises, falls)) < test.monotoneShare * Double(changes) else { return false }
        if preferredRoles.contains(channel.role) { return true }
        var seen = Set<Double>()
        for value in channel.values where value.isFinite {
            seen.insert(value)
            if seen.count > test.maximumStatusValues { return true }
        }
        return false
    }

    /// The roles both sessions recorded and either could be placed by, most telling first: what the
    /// driver can line them up by.
    public static func sharedRoles(
        _ reference: TelemetrySession, _ other: TelemetrySession, test: ChannelTest = ChannelTest()
    ) -> [ChannelRole] {
        let shared = Set(reference.orderedChannels.map(\.role)).intersection(other.orderedChannels.map(\.role))
            .filter { !excludes($0) }
        func usable(_ role: ChannelRole) -> Bool {
            guard let ours = reference[role], let theirs = other[role] else { return false }
            return canPlace(ours, test: test) && canPlace(theirs, test: test)
        }
        let preferred = preferredRoles.filter { shared.contains($0) && usable($0) }
        let rest = reference.orderedChannels.map(\.role).filter { role in
            shared.contains(role) && !preferredRoles.contains(role) && usable(role)
        }
        return preferred + rest
    }

    /// The clock, the lap and where the car is: recorded, but what lining up by would mislead.
    static let structural: Set<ChannelRole> = [.time, .latitude, .longitude, .distance, .lap]

    /// Whether `role` is left out of what a file can be lined up by: the clock, the lap and where
    /// the car is (`structural`), and — by its class, so a new one cannot slip in (#865) — every
    /// channel the app works out itself and every one that describes the GPS receiver rather than
    /// the car. The menu offered *By GPS accuracy* and *By Grip used*.
    public static func excludes(_ role: ChannelRole) -> Bool {
        structural.contains(role) || role.origin != .recorded
    }

    /// Where `other` fits against `reference` by `role` (else the first shared role); `nil` when they
    /// share none, or a channel is flat or too short to say. Only placements sharing at least
    /// `minimumOverlap` seconds are tried, or the whole of the shorter file when it is shorter than
    /// that — and then the result says so and is not confident.
    public static func align(
        _ other: TelemetrySession, to reference: TelemetrySession, by role: ChannelRole? = nil, rate: Double = 10,
        minimumOverlap: Double = defaultMinimumOverlap, ranking: SignalCorrelation.Ranking = defaultRanking
    ) -> Result? {
        guard let role = role ?? sharedRoles(reference, other).first, let theirs = other[role],
            let ours = reference[role], let theirsUnit = Optional(theirs.unit)
        else { return nil }
        // The same unit on both sides, so a km/h log and an m/s log compare.
        let converted = theirs.values.map { theirsUnit.convert($0, to: ours.unit) ?? $0 }
        let a = SignalCorrelation.resample(times: theirs.times, values: converted, rate: rate)
        let b = SignalCorrelation.resample(times: ours.times, values: ours.values, rate: rate)
        let shortIsOther = a.values.count <= b.values.count
        let short = SignalCorrelation.normalise(shortIsOther ? a.values : b.values, window: 0)
        let long = SignalCorrelation.normalise(shortIsOther ? b.values : a.values, window: 0)
        // Every placement sharing at least the minimum, counted in samples (a span of n seconds is
        // n × rate + 1 of them), or the whole of the shorter file. Not half the shorter file, as
        // before: two long files that share a minute of a long log are found too (#842). The half
        // sample keeps `bestOffset`'s rounding down from losing the last one.
        let needed = (minimumOverlap * rate - 1e-9).rounded(.up) + 1
        let fraction = short.isEmpty ? 1 : min(1, (needed + 0.5) / Double(short.count))
        guard
            let found = SignalCorrelation.bestOffset(
                short: short, long: long, rate: rate, minimumOverlap: fraction, ranking: ranking)
        else { return nil }
        // found.offset: short-axis second s ↔ long-axis second s + found.offset, each from its own start.
        let offset =
            shortIsOther
            ? b.start + found.offset - a.start
            : -(a.start + found.offset - b.start)
        let otherStart = other.timeRange?.lowerBound ?? a.start
        let referenceStart = reference.timeRange?.lowerBound ?? b.start
        return Result(
            offset: offset, role: role, score: found.score, prominence: found.prominence, hasRival: found.hasRival,
            overlap: found.overlap, minimumOverlap: minimumOverlap, begins: otherStart + offset - referenceStart)
    }
}
