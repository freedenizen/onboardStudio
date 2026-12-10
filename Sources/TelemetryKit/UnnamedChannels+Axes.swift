import Foundation

/// Which of a logger's own accelerometer axes is likeliest to be **Lateral G** and which
/// **Longitudinal G** (#817), so the attribute window's column menu can offer them first, as it does
/// the RPM and the pedals (#789).
///
/// An accelerometer that writes its axes as the logger is mounted (`x`, `y`, `z`) says nothing of
/// which points across the car. The GPS does: the car's acceleration along its path is the speed's
/// rate of change, and across it the speed times the rate the heading turns. The axis that moves
/// with each is that attribute, whatever it is called. One axis carries gravity: it sits near 1 g
/// and barely moves, and is never offered.
///
/// An axis can follow the car the wrong way round: a logger mounted backwards, or one that counts a
/// left turn positive where the app counts a right one (`ChannelRole.lateralG`). It is still the
/// right axis, so it is offered, marked as reversed; choosing it reads it with its sign turned
/// (`AttributeMapping.reversed`), so every object and Coaching see the car the right way round.
///
/// Nothing here binds anything: it only orders a menu (#799). Every threshold is a parameter of
/// `LikelyThresholds`.
extension UnnamedChannels {
    /// The attributes an accelerometer axis is offered for.
    public static let axisAttributes: [ChannelRole] = [.lateralG, .longitudinalG]

    /// An accelerometer axis offered for one attribute, and how well it follows the GPS.
    public struct AxisCandidate: Hashable, Sendable {
        /// The column it is read from.
        public var name: String
        /// Correlation, while the car moves, with the acceleration the GPS gives on that attribute's
        /// axis, −1…1: positive along the car when it accelerates, across it in a right turn.
        public var correlation: Double

        public init(name: String, correlation: Double) {
            self.name = name
            self.correlation = correlation
        }

        /// How closely it follows the car, whichever way round: 0…1.
        public var agreement: Double { abs(correlation) }
        /// It follows the car with its sign the other way round, and is read reversed when chosen.
        public var reversed: Bool { correlation < 0 }
    }

    /// How one axis moves with the car: what the ranking judges it by.
    public struct AxisBehaviour: Hashable, Sendable {
        public var name: String
        /// Its mean while moving, in g.
        public var mean: Double
        /// Its standard deviation while moving, smoothed as the GPS's acceleration is, in g.
        public var spread: Double
        /// Correlation with the GPS's acceleration along the path; `nil` when it cannot be measured.
        public var longitudinalCorrelation: Double?
        /// Correlation with the GPS's acceleration across the path, right turn positive; `nil`
        /// without a heading, or when it cannot be measured.
        public var lateralCorrelation: Double?
    }

    /// Whether `channel` may be an accelerometer axis with no attribute: a channel in g with a name
    /// of the logger's own, not an attribute or the alias of a column already mapped to one.
    /// Judged by its unit, never by its name.
    static func isAxisCandidate(_ channel: Channel, attributeColumns: Set<String>) -> Bool {
        !channel.role.isStandard && channel.unit == .gForce && !attributeColumns.contains(channel.name)
    }

    /// The columns of a session's channels that already feed an attribute.
    static func attributeColumns(in session: TelemetrySession) -> Set<String> {
        Set(session.orderedChannels.filter(\.role.isStandard).map(\.name))
    }

    /// The accelerometer axes of `session` that no attribute reads.
    public static func axisCandidates(in session: TelemetrySession) -> [Channel] {
        let taken = attributeColumns(in: session)
        return session.orderedChannels.filter { isAxisCandidate($0, attributeColumns: taken) }
    }

    /// Each G attribute's likely axes, best first; empty without a speed, or when no axis follows
    /// the car. Lateral G needs a heading too.
    public static func likelyAxes(
        in session: TelemetrySession, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> [ChannelRole: [AxisCandidate]] {
        guard let speed = session[.speed] else { return [:] }
        let candidates = axisCandidates(in: session)
        guard !candidates.isEmpty else { return [:] }
        let yaw = TurnDirection.yawRate(of: session)
        let behaviours = candidates.compactMap {
            axisBehaviour(of: $0, speed: speed, yawRate: yaw, thresholds: thresholds)
        }
        var ranked: [ChannelRole: [AxisCandidate]] = [:]
        for role in axisAttributes {
            let axes = rankAxes(behaviours, for: role, thresholds: thresholds)
            if !axes.isEmpty { ranked[role] = axes }
        }
        return ranked
    }

    /// The behaviours that follow `role`'s axis, best first: neither gravity nor an axis that
    /// follows the car too loosely.
    public static func rankAxes(
        _ behaviours: [AxisBehaviour], for role: ChannelRole, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> [AxisCandidate] {
        let fitting: [AxisCandidate] = behaviours.compactMap { axis in
            guard !isGravity(axis, thresholds: thresholds) else { return nil }
            let correlation: Double? =
                switch role {
                case .lateralG: axis.lateralCorrelation
                case .longitudinalG: axis.longitudinalCorrelation
                default: nil
                }
            guard let correlation, abs(correlation) >= thresholds.axisCorrelation else { return nil }
            return AxisCandidate(name: axis.name, correlation: correlation)
        }
        return Array(fitting.sorted { $0.agreement > $1.agreement }.prefix(thresholds.limit))
    }

    /// An axis that sits near 1 g and barely moves: the one gravity is on.
    public static func isGravity(_ axis: AxisBehaviour, thresholds: LikelyThresholds = LikelyThresholds()) -> Bool {
        thresholds.gravityMean.contains(abs(axis.mean)) && axis.spread <= thresholds.gravitySpread
    }

    /// Measures how `channel` moves with the car; `nil` when too little was recorded while moving.
    ///
    /// Read on a grid of `axisRate` points a second. At each, the axis is averaged over
    /// `accelerationWindow`, the span the speed's change is measured over, so a logger's vibration
    /// does not count against it.
    public static func axisBehaviour(
        of channel: Channel, speed: Channel, yawRate: Channel?, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> AxisBehaviour? {
        guard let first = channel.firstTime, let last = channel.lastTime, let speedFirst = speed.firstTime,
            let speedLast = speed.lastTime, thresholds.axisRate > 0
        else { return nil }
        let start = max(first, speedFirst)
        let end = min(last, speedLast)
        guard end > start else { return nil }
        let points = Int(((end - start) * thresholds.axisRate).rounded(.down)) + 1
        let step = max(1, points / max(1, thresholds.maximumSamples))
        let half = thresholds.accelerationWindow / 2
        let gravity = 9.80665
        var values: [Double] = []
        var along: [Double] = []
        var across: [Double] = []
        var acrossValues: [Double] = []
        var sum = 0.0
        for index in stride(from: 0, to: points, by: step) {
            let time = start + Double(index) / thresholds.axisRate
            guard let now = speed.value(at: time), now > thresholds.movingSpeed,
                let before = speed.value(at: time - half), let after = speed.value(at: time + half)
            else { continue }
            let value = averaged(channel, at: time, over: thresholds.accelerationWindow)
            guard value.isFinite else { continue }
            sum += channel.value(at: time) ?? value
            values.append(value)
            along.append((after - before) / thresholds.accelerationWindow / gravity)
            if let yaw = yawRate?.value(at: time) {
                across.append(now * yaw * .pi / 180 / gravity)
                acrossValues.append(value)
            }
        }
        guard values.count >= thresholds.minimumSamples else { return nil }
        let count = Double(values.count)
        let mean = values.reduce(0, +) / count
        let spread = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / count).squareRoot()
        return AxisBehaviour(
            name: channel.name, mean: sum / count, spread: spread,
            longitudinalCorrelation: correlation(values, along),
            lateralCorrelation: acrossValues.count >= thresholds.minimumSamples
                ? correlation(acrossValues, across) : nil)
    }

    /// The channel's mean over `window` seconds about `time`, from five readings across it.
    static func averaged(_ channel: Channel, at time: Double, over window: Double) -> Double {
        let readings = (-2...2).compactMap { channel.value(at: time + Double($0) * window / 4) }
        guard !readings.isEmpty else { return .nan }
        return readings.reduce(0, +) / Double(readings.count)
    }

    /// What the column menu says beside a likely axis, so the order can be trusted (#817): "follows
    /// the car's cornering closely · reversed".
    public static func note(
        for candidate: AxisCandidate, as role: ChannelRole, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> String {
        let what = role == .lateralG ? "the car's cornering" : "the car's braking and accelerating"
        let how =
            candidate.agreement >= thresholds.axisClose
            ? " closely" : candidate.agreement < thresholds.axisLoose ? " loosely" : ""
        return "follows \(what)\(how)" + (candidate.reversed ? " · reversed" : "")
    }
}
