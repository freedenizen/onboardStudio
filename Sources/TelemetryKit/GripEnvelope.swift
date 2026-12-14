import Foundation

/// How much combined G a car has shown it can reach, in each direction round the friction circle
/// (#558): braking, cornering either way, accelerating, and every mix of them. A car brakes harder
/// than it accelerates and may corner harder one way than the other, so the limit is a shape, not
/// a circle.
///
/// Each reach is a high percentile of the combined G measured in that direction rather than the
/// single highest, so one spike — a kerb, a bump in the logger's mount — does not set the limit.
public struct GripEnvelope: Hashable, Codable, Sendable {
    /// Sectors round the circle.
    public static let directions = 16

    /// The combined G reached in each direction, in g, sector 0 centred on straight braking and
    /// going round through cornering right, accelerating and cornering left.
    public var reach: [Double]

    public init(reach: [Double]) {
        self.reach = reach.count == Self.directions ? reach : Array(repeating: reach.max() ?? 1, count: Self.directions)
    }

    /// The same reach every way: a circle.
    public init(circle radius: Double) { reach = Array(repeating: radius, count: Self.directions) }

    /// The most the car reached any way.
    public var peak: Double { reach.max() ?? 0 }
    /// Straight braking, cornering (the better side) and accelerating, for a sentence.
    public var braking: Double { reach[0] }
    public var cornering: Double { max(reach[4], reach[12]) }
    public var accelerating: Double { reach[8] }

    /// The sector a direction falls in; `longitudinal` positive accelerating, `lateral` positive right.
    static func sector(lateral: Double, longitudinal: Double) -> Double {
        // 0 at straight braking (longitudinal negative), clockwise through right.
        var angle = atan2(lateral, -longitudinal)
        if angle < 0 { angle += 2 * .pi }
        return angle / (2 * .pi) * Double(directions)
    }

    /// The limit in the direction of a point, between the two sectors either side of it.
    public func limit(lateral: Double, longitudinal: Double) -> Double {
        let position = Self.sector(lateral: lateral, longitudinal: longitudinal)
        let lower = Int(position.rounded(.down)) % Self.directions
        let upper = (lower + 1) % Self.directions
        let fraction = position - position.rounded(.down)
        return reach[lower] * (1 - fraction) + reach[upper] * fraction
    }

    /// How much of the limit a point uses: 0 at rest, 1 at the limit, above 1 past it.
    public func used(lateral: Double, longitudinal: Double) -> Double {
        let combined = hypot(lateral, longitudinal)
        let limit = limit(lateral: lateral, longitudinal: longitudinal)
        return limit > 0 ? combined / limit : 0
    }

    /// Every reach times `factor`: the driver's own adjustment.
    public func scaled(by factor: Double) -> GripEnvelope { GripEnvelope(reach: reach.map { $0 * factor }) }

    /// The envelope of points `(lateral, longitudinal)` in g; `nil` with too few to say. A sector
    /// with too few points of its own takes its neighbours' reach.
    public static func measure(
        _ points: [(lateral: Double, longitudinal: Double)], percentile: Double = 0.98, minimumPerSector: Int = 8
    ) -> GripEnvelope? {
        var sectors = Array(repeating: [Double](), count: directions)
        for point in points where point.lateral.isFinite && point.longitudinal.isFinite {
            let combined = hypot(point.lateral, point.longitudinal)
            guard combined > 0.05 else { continue }
            let index = Int(sector(lateral: point.lateral, longitudinal: point.longitudinal).rounded()) % directions
            sectors[index].append(combined)
        }
        var reach: [Double?] = sectors.map { values in
            guard values.count >= minimumPerSector else { return nil }
            let sorted = values.sorted()
            return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * percentile))]
        }
        // Braking and cornering both ways are the least a lap shows; without them there is no shape.
        guard reach.compactMap({ $0 }).count >= directions / 4, reach[0] != nil, reach[4] != nil || reach[12] != nil
        else { return nil }
        for _ in 0..<directions where reach.contains(where: { $0 == nil }) {
            reach = reach.indices.map { index in
                reach[index]
                    ?? {
                        let neighbours = [
                            reach[(index + directions - 1) % directions], reach[(index + 1) % directions],
                        ]
                        .compactMap { $0 }
                        return neighbours.isEmpty ? nil : neighbours.reduce(0, +) / Double(neighbours.count)
                    }()
            }
        }
        return GripEnvelope(reach: reach.map { $0 ?? 0 })
    }

    /// Several sessions' envelopes as a range: the typical one (the median each way) and the best.
    /// `nil` for none.
    ///
    /// The best each way is the most a session reached that another session came near (#859): one
    /// session reaching more than `agreement` (a share) above the next is not believed alone, and
    /// the next session's reach is the best instead. One file with a run of samples no car makes
    /// therefore cannot set the top for every session of the car. A single session is its own best.
    /// The typical is never above the best.
    public static func range(of envelopes: [GripEnvelope], agreement: Double = 0.25) -> (
        typical: GripEnvelope, best: GripEnvelope
    )? {
        guard !envelopes.isEmpty else { return nil }
        let margin = agreement.isNaN ? 0 : max(0, agreement)
        var typical: [Double] = []
        var best: [Double] = []
        for index in 0..<directions {
            let values = envelopes.map { $0.reach[index] }.sorted()
            let top = values[values.count - 1]
            let next = values.count > 1 ? values[values.count - 2] : top
            let most = margin.isInfinite || top <= next * (1 + margin) ? top : next
            best.append(most)
            typical.append(min(values[values.count / 2], most))
        }
        return (GripEnvelope(reach: typical), GripEnvelope(reach: best))
    }
}

extension GripEnvelope {
    /// How a session's envelope is learned from its laps (#859), every threshold a parameter.
    public struct Options: Hashable, Codable, Sendable {
        /// The share of a direction's samples at or below its reach.
        public var percentile = 0.98
        /// The least samples a direction needs for a reach of its own — at a lap profile's 2 m step,
        /// 32 m of driving that way over the session's laps. A direction with fewer takes its
        /// neighbours' reach, so a handful of samples where the laps seldom go cannot set it.
        public var minimumPerSector = 16
        /// How far (g) a sample's combined G may stand above the combined G the lap's other source
        /// gives at the same point and still count: the GPS's for G the logger recorded, the
        /// logger's for G read from the GPS. Further than that, one of the two is wrong there, and
        /// the moment shows nothing of the car's grip.
        public var sourceToleranceG = 0.6
        /// Below this speed (m/s) the car is not being driven.
        public var movingSpeed = 8.0

        public init() {}
    }

    /// A lap as an envelope learns it (#859): its profile with its G read as Coaching reads it, and
    /// the combined G its other source gives at each of the profile's points to check it against —
    /// the GPS's when the G is the logger's, the logger's when it is the GPS's. The logger's
    /// combined G is the same whichever way round its axes were mapped, so it can check the GPS
    /// even on a lap whose recorded G did not follow the car, when another lap of the session
    /// shows it is the car's G. `other` is `nil` when the lap has no second source to trust, or
    /// one that does not move enough to judge by.
    public struct GripLap: Sendable {
        public let profile: LapProfile
        public let other: [Double]?

        public init(profile: LapProfile, other: [Double]?) {
            self.profile = profile
            self.other = other.flatMap { $0.count == profile.distances.count ? $0 : nil }
        }
    }

    /// The envelope of `session`'s complete laps, from the G its profiles carry (recorded, else
    /// derived from the speed trace and the path), at speeds a car is being driven at.
    ///
    /// Each lap is read as Coaching reads it (#828): a lap whose recorded G does not follow the car
    /// (`GChannelCheck`) gives the G the GPS says instead, so a limit is never learned from axes
    /// swapped or reversed on some laps — unless the session's project was saved before that check
    /// (`legacyMappedGUnchecked`). A turn right counts positive whatever the logger's convention
    /// (#830), so one car's sessions from different loggers learn the same shape. A sample that
    /// stands well above what the lap's other source says is left out (#859).
    public static func measure(
        _ session: TelemetrySession, options: Options = .init(), gChannels: GChannelCheck.Options = .init()
    ) -> GripEnvelope? {
        measure(laps: lapsReadForGrip(of: session, gChannels: gChannels), options: options)
    }

    /// `session`'s complete laps, each with its G read as an envelope learns it (#828, #830, #859).
    public static func lapsReadForGrip(of session: TelemetrySession, gChannels: GChannelCheck.Options = .init())
        -> [GripLap]
    {
        let laps = session.laps.filter { $0.isComplete && $0.end != nil && $0.kind == .lap }
        return readForGrip(laps.compactMap { LapProfile(lap: $0, in: session) }, of: session, gChannels: gChannels)
    }

    /// `profiles`, laps of `session`, each with its G read as an envelope learns it (#828, #830, #859).
    public static func readForGrip(
        _ profiles: [LapProfile], of session: TelemetrySession, gChannels: GChannelCheck.Options = .init()
    ) -> [GripLap] {
        let read = readingG(of: profiles, unchecked: session.legacyMappedGUnchecked, options: gChannels)
        // The logger's G checks the GPS only when some lap shows it is the car's G, mapped right
        // there: on a lap where it was mapped the wrong way round its size still is, but a channel
        // that follows the car on no lap may be another quantity altogether.
        let loggerIsG = zip(profiles, read).contains { original, read in
            !read.fromGPS
                && (original.source(of: .lateralG) == .recorded || original.source(of: .longitudinalG) == .recorded)
        }
        // A project saved before G was checked (#828) reads every sample as recorded, unchecked.
        let unchecked = session.legacyMappedGUnchecked
        return zip(profiles, read).map { original, read in
            GripLap(
                profile: read.profile,
                other: unchecked || (read.fromGPS && !loggerIsG)
                    ? nil
                    : otherSource(
                        of: read.profile, original: original, fromGPS: read.fromGPS,
                        minimumSpread: gChannels.minimumSpreadG))
        }
    }

    /// The combined G the source `read` does not carry gives at each of its points: the logger's
    /// own G (`original`) when `read` came from the GPS, else the GPS's for each axis the logger
    /// recorded. `nil` without a second source, or with one whose spread over the lap is under
    /// `minimumSpread` g — a flat channel is the wrong channel and says nothing of the other.
    static func otherSource(of read: LapProfile, original: LapProfile, fromGPS: Bool, minimumSpread: Double)
        -> [Double]?
    {
        let other: [Double]
        if fromGPS {
            guard let lateral = original.channels[.lateralG], let longitudinal = original.channels[.longitudinalG]
            else { return nil }
            other = zip(lateral, longitudinal).map { hypot($0, $1) }
        } else {
            let recordsLateral = read.source(of: .lateralG) == .recorded
            let recordsLongitudinal = read.source(of: .longitudinalG) == .recorded
            guard recordsLateral || recordsLongitudinal, let lateral = read.channels[.lateralG],
                let longitudinal = read.channels[.longitudinalG]
            else { return nil }
            let gps = read.gpsDerivedG()
            // An axis the GPS cannot give (no heading) is set against itself, so only the other is checked.
            let gpsLateral = recordsLateral ? gps.lateral ?? lateral : lateral
            let gpsLongitudinal = recordsLongitudinal ? gps.longitudinal ?? longitudinal : longitudinal
            guard gpsLateral.count == lateral.count, gpsLongitudinal.count == longitudinal.count else { return nil }
            other = zip(gpsLateral, gpsLongitudinal).map { hypot($0, $1) }
        }
        guard other.count == read.distances.count, GChannelCheck.spread(other) >= minimumSpread else { return nil }
        return other
    }

    /// The envelope of `laps`' G at speeds a car is being driven at, leaving out each sample that
    /// stands more than `options.sourceToleranceG` above its lap's other source (#859).
    public static func measure(laps: [GripLap], options: Options = .init()) -> GripEnvelope? {
        let points = laps.flatMap { lap in
            let profile = lap.profile
            return profile.distances.indices.compactMap { index -> (lateral: Double, longitudinal: Double)? in
                guard let lateral = profile.channels[.lateralG]?[index],
                    let longitudinal = profile.channels[.longitudinalG]?[index],
                    (profile.channels[.speed]?[index] ?? options.movingSpeed) >= options.movingSpeed
                else { return nil }
                if let other = lap.other, hypot(lateral, longitudinal) - other[index] > options.sourceToleranceG {
                    return nil
                }
                return (lateral, longitudinal)
            }
        }
        return measure(points, percentile: options.percentile, minimumPerSector: options.minimumPerSector)
    }
}

extension GripEnvelope {
    /// `gripUsed` (#558): at every sample the logger recorded both G, the share of the grip the car
    /// reached in that session it is using, 0–100 %. Against the session's own envelope, so a video
    /// renders the same whatever the logbook learns later; `nil` without recorded lateral and
    /// longitudinal G, or too little driving to know the envelope.
    ///
    /// On a lap whose recorded G does not follow the car (#828), each sample is the G the GPS says
    /// instead, as the envelope the Logbook learns reads it; `gChannels` `nil` reads every sample
    /// as recorded, as a project saved before did (`legacyGripUsedUnchecked`).
    ///
    /// Read in the session's own convention for a turn, not right positive as the Logbook learns it
    /// (#830): a share of the session's own envelope is the same either way round, so a video saved
    /// before renders as it did.
    public static func gripUsedChannel(
        of session: TelemetrySession, movingSpeed: Double = 8, gChannels: GChannelCheck.Options? = .init()
    ) -> Channel? {
        guard session[.gripUsed] == nil, let lateral = session[.lateralG], let longitudinal = session[.longitudinalG]
        else { return nil }
        let speed = session[.speed]
        var samples = zip(lateral.times, lateral.values).compactMap { time, lat -> GSample? in
            guard let long = longitudinal.value(at: time), lat.isFinite, long.isFinite else { return nil }
            return GSample(time: time, lateral: lat, longitudinal: long)
        }
        if let gChannels { readFromGPS(&samples, in: session, options: gChannels) }
        let moving = samples.filter { sample in
            (speed?.value(at: sample.time) ?? movingSpeed).map { $0 >= movingSpeed } ?? true
        }
        guard samples.count >= 4,
            let envelope = measure(moving.map { ($0.lateral, $0.longitudinal) })
        else { return nil }
        return Channel(
            role: .gripUsed, name: "Grip used", unit: .percent, times: samples.map(\.time),
            values: samples.map { min(150, envelope.used(lateral: $0.lateral, longitudinal: $0.longitudinal) * 100) })
    }

    /// A moment's G.
    struct GSample {
        let time: Double
        var lateral: Double
        var longitudinal: Double
    }

    /// `samples` (in time order) on the laps of `session` whose recorded G does not follow the car,
    /// set to the G the GPS says at their moment, counting a turn the way the session's laps that
    /// follow it do. A lap with no heading to give lateral G keeps what was recorded.
    static func readFromGPS(_ samples: inout [GSample], in session: TelemetrySession, options: GChannelCheck.Options) {
        let profiles = session.laps.filter { isAffordableToCheck($0, in: session) }.compactMap {
            LapProfile(lap: $0, in: session)
        }
        let checks = profiles.map { GChannelCheck($0, options: options) }
        let followed = checks.compactMap { check in check.flatMap { $0.followsCar ? $0.lateral : nil } }
        let leftPositive = followed.filter { $0 < 0 }.count * 2 > followed.count
        for (read, check) in zip(profiles, checks) where check.map({ !$0.followsCar }) ?? false {
            let gps = read.readingGFromGPS()
            let profile = leftPositive ? gps.mirroringLateralG() : gps
            guard let lateral = profile.channels[.lateralG], let longitudinal = profile.channels[.longitudinalG],
                let first = profile.times.first, let last = profile.times.last, profile.times.count > 1
            else { continue }
            var point = 0
            var index = firstSample(in: samples, from: first)
            while index < samples.count, samples[index].time <= last {
                let time = samples[index].time
                while point < profile.times.count - 2, profile.times[point + 1] < time { point += 1 }
                let span = profile.times[point + 1] - profile.times[point]
                let fraction = span > 0 ? min(1, max(0, (time - profile.times[point]) / span)) : 0
                samples[index].lateral = lateral[point] + (lateral[point + 1] - lateral[point]) * fraction
                samples[index].longitudinal =
                    longitudinal[point] + (longitudinal[point + 1] - longitudinal[point]) * fraction
                index += 1
            }
        }
    }

    /// The most grid points the check may cost a lap for each sample of its distance channel: 200 m
    /// between samples at the profile's 2 m step, more than a car covers between two fixes of a 1 Hz
    /// GPS. Every import builds Grip Used, so its cost stays in proportion to the file.
    static let checkedPointsPerSample = 100.0

    /// Whether `lap` has an end and a length its samples can account for, so checking its G costs
    /// no more than `checkedPointsPerSample` for each. A lap that claims more is damaged data; its G
    /// is kept as recorded, as every lap's was before #828.
    static func isAffordableToCheck(_ lap: Lap, in session: TelemetrySession, stepMeters: Double = 2) -> Bool {
        guard let end = lap.end, end > lap.start, let distance = session[.distance],
            let from = distance.value(at: lap.start), let to = distance.value(at: end)
        else { return false }
        let samples = distance.times.firstIndex(atOrAfter: end) - distance.times.firstIndex(atOrAfter: lap.start) + 1
        return ((to - from) / stepMeters) <= checkedPointsPerSample * Double(max(1, samples))
    }

    /// The first of `samples` (in time order) at or after `time`; their count when none is.
    static func firstSample(in samples: [GSample], from time: Double) -> Int {
        var low = 0
        var high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// `profiles`, of one session, each read as Coaching reads a lap (#818, #828): with its G from the
    /// GPS when its recorded G does not follow the car, unless `unchecked`. Every lap counts a turn
    /// right positive (#830): recorded lateral G that counts a left turn positive is mirrored, by
    /// the lap's own measure or else by the session's other laps; a lap neither can tell for is
    /// left as it is.
    static func readingG(of profiles: [LapProfile], unchecked: Bool, options: GChannelCheck.Options) -> [(
        profile: LapProfile, fromGPS: Bool
    )] {
        let checks = profiles.map { GChannelCheck($0, options: options) }
        let own = zip(profiles, checks).map { profile, check in
            profile.lateralGConvention(check: check, options: options)
        }
        let session = LateralGConvention.vote(
            zip(profiles, own).map { $0.source(of: .lateralG) == .recorded ? $1 : nil })
        return profiles.indices.map { index in
            let profile = profiles[index]
            if !unchecked, let check = checks[index], !check.followsCar { return (profile.readingGFromGPS(), true) }
            let recorded = profile.source(of: .lateralG) == .recorded
            return (profile.countingRightTurnsPositive(from: own[index] ?? (recorded ? session : nil)), false)
        }
    }
}

extension LapProfile {
    /// This profile with its lateral G counting the other way round.
    func mirroringLateralG() -> LapProfile {
        guard let lateral = channels[.lateralG] else { return self }
        var channels = channels
        channels[.lateralG] = lateral.map { -$0 }
        return LapProfile(self, channels: channels, sources: sources)
    }
}

extension GripEnvelope {
    /// The limit as a closed shape (#631): `count` points `(lateral, longitudinal)` in g, evenly
    /// round the circle from straight braking, clockwise through cornering right, each at the reach
    /// the envelope gives that direction.
    public func outline(points count: Int = 64) -> [(lateral: Double, longitudinal: Double)] {
        let steps = max(count, Self.directions)
        return (0..<steps).map { index in
            let angle = Double(index) / Double(steps) * 2 * .pi
            // The direction `sector` reads: braking (longitudinal negative) at 0, right at a quarter.
            let lateral = sin(angle)
            let longitudinal = -cos(angle)
            let reach = limit(lateral: lateral, longitudinal: longitudinal)
            return (lateral * reach, longitudinal * reach)
        }
    }
}
