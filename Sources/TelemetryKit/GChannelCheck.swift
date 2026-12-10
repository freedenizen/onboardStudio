import Foundation

/// Whether a lap's recorded G follows the car (#818): each recorded axis set against what the GPS
/// says the car did on the same lap — longitudinal G from the speed trace, lateral G from speed and
/// the bend of the path, as `LapProfile` derives them when nothing is recorded.
///
/// In a project the recorded G is whatever the user mapped to Lateral G and Longitudinal G. Two
/// axes mapped the wrong way round put cornering where braking should be, and a corner then reads
/// more than all of the grip. Correlation over the lap catches that without trusting either
/// trace's scale: the two agree in shape when the channel is the right one, whatever its noise or
/// its mount, and do not when it is another axis or another quantity.
public struct GChannelCheck: Sendable, Equatable {
    /// The thresholds, every one a parameter.
    public struct Options: Sendable, Hashable, Codable {
        /// The least correlation over the lap between recorded longitudinal G and the speed trace's
        /// for the channel to follow the car. Signed: braking is negative on every logger, so a
        /// channel that reads braking as accelerating fails.
        public var minimumLongitudinalCorrelation = 0.5
        /// The least correlation, of either sign, between recorded lateral G and the GPS path's.
        /// Either sign, because loggers disagree on which way is positive (`TurnDirection`): ISO
        /// 8855, which RaceChrono follows, makes a left turn positive.
        public var minimumLateralCorrelation = 0.5
        /// An axis the GPS shows less movement on than this (g, standard deviation over the lap) is
        /// not judged: a lap that barely brakes or turns says nothing about the channel.
        public var minimumSpreadG = 0.05

        public init() {}
    }

    /// The correlation of recorded longitudinal G with the speed trace's over the lap; `nil` when
    /// it is not recorded or could not be judged.
    public let longitudinal: Double?
    /// The correlation of recorded lateral G with the GPS path's; `nil` when it is not recorded or
    /// could not be judged.
    public let lateral: Double?
    /// Whether every recorded axis that could be judged follows the car.
    public let followsCar: Bool

    /// `profile`'s recorded G against its GPS-derived G; `nil` when it records neither axis.
    public init?(_ profile: LapProfile, options: Options = Options()) {
        let recordsLongitudinal = profile.source(of: .longitudinalG) == .recorded
        let recordsLateral = profile.source(of: .lateralG) == .recorded
        guard recordsLongitudinal || recordsLateral else { return nil }
        let gps = profile.gpsDerivedG()
        let points = profile.smoothingPoints
        func correlation(_ role: ChannelRole, against derived: [Double]?) -> Double? {
            guard profile.source(of: role) == .recorded, let recorded = profile.channels[role], let derived,
                recorded.count == derived.count, Self.spread(derived) >= options.minimumSpreadG
            else { return nil }
            // Smoothed as the derived trace is, so the logger's vibration does not count against it.
            // A flat recorded channel follows nothing: it is the wrong channel.
            return TurnDirection.pearson(LapProfile.smoothed(recorded, points: points), derived) ?? 0
        }
        longitudinal = recordsLongitudinal ? correlation(.longitudinalG, against: gps.longitudinal) : nil
        lateral = recordsLateral ? correlation(.lateralG, against: gps.lateral) : nil
        followsCar =
            (longitudinal.map { $0 >= options.minimumLongitudinalCorrelation } ?? true)
            && (lateral.map { abs($0) >= options.minimumLateralCorrelation } ?? true)
    }

    /// Standard deviation.
    static func spread(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
    }
}

extension LapProfile {
    /// The grid points the derived channels are averaged over.
    var smoothingPoints: Int { max(1, Int((smoothingMeters / stepMeters).rounded())) }

    /// Longitudinal and lateral G as the GPS says them, whatever was recorded: what a lap with no
    /// recorded G carries. Lateral is `nil` without a heading.
    func gpsDerivedG() -> (longitudinal: [Double]?, lateral: [Double]?) {
        let speed = channels[.speed] ?? Self.speeds(distances: distances, elapsed: elapsed)
        let points = smoothingPoints
        let longitudinal = Self.smoothed(Self.longitudinalG(speed: speed, distances: distances), points: points)
        let lateral = heading.map { heading in
            Self.smoothed(Self.lateralG(speed: speed, heading: heading, distances: distances), points: points)
        }
        return (longitudinal, lateral)
    }

    /// This profile with its G read from the GPS, as a lap with no recorded G is (#818). A recorded
    /// lateral G with no heading to replace it is dropped rather than kept beside a derived
    /// longitudinal one. The profile itself when it records no G.
    public func readingGFromGPS() -> LapProfile {
        guard source(of: .longitudinalG) == .recorded || source(of: .lateralG) == .recorded else { return self }
        let gps = gpsDerivedG()
        var channels = channels
        var sources = sources
        channels[.longitudinalG] = gps.longitudinal
        sources[.longitudinalG] = gps.longitudinal == nil ? nil : .speedTrace
        channels[.lateralG] = gps.lateral
        sources[.lateralG] = gps.lateral == nil ? nil : .position
        return LapProfile(self, channels: channels, sources: sources)
    }

    /// This profile as Coaching reads it from `session` (#818): with its G read from the GPS when its
    /// recorded G does not follow the car, unless the session's project was saved before that
    /// check (`legacyMappedGUnchecked`). `fromGPS` says whether it was.
    public func checkingG(in session: TelemetrySession, options: GChannelCheck.Options) -> (
        profile: LapProfile, fromGPS: Bool
    ) {
        guard !session.legacyMappedGUnchecked, let check = GChannelCheck(self, options: options), !check.followsCar
        else { return (self, false) }
        return (readingGFromGPS(), true)
    }
}
