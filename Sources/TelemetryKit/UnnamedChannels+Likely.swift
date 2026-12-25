import Foundation

/// Which channel with no name is likeliest to be the RPM, the throttle, the brake or the gear
/// (#789), and which accelerometer axis is likeliest to be Lateral G and Longitudinal G (#817,
/// `UnnamedChannels+Axes.swift`), so the attribute window's column menu can offer those first.
///
/// A range alone does not tell them apart. In a real archive the engine speed runs from idle into
/// the thousands, and so does a brake pressure in the logger's own numbers: the guide's rule of
/// thumb ("a few hundred to several thousand is the RPM") fits both, and the wrong one was picked
/// in the v0.39.0 review. What does tell them apart is how each moves with the car:
///
/// - the **engine speed** rises and falls with the road speed within a gear, so it correlates with
///   it, and an engine seldom reads nought while the car is moving. A brake pressure correlates
///   with the speed hardly at all and reads nought for most of a lap;
/// - the **throttle** goes with the car gathering speed, and the **brake** with it losing speed
///   and is off most of the time;
/// - the **gear** is a small whole number that goes up as the speed does.
///
/// Nothing here binds anything: it only orders a menu (CLAUDE.md's flexibility rule). Every
/// threshold is a parameter of `LikelyThresholds`, and a session without a speed channel has no
/// likely channels at all, because then there is no behaviour to judge by.
extension UnnamedChannels {
    /// The attributes a likely channel is offered for.
    public static let rankedAttributes: [ChannelRole] = [
        .rpm, .throttle, .brake, .brakePressureFront, .brakePressureRear, .gear,
    ]

    /// What decides that a channel behaves like an attribute. The defaults separate the engine
    /// speed from every other numbered channel in the thousands in each real archive tried.
    public struct LikelyThresholds: Hashable, Sendable {
        /// The car is moving above this, in metres per second: below it the engine idles and
        /// the pedals say nothing about the speed.
        public var movingSpeed = 5.0
        /// A value within this share of the channel's top from nought reads as nought.
        public var nearZero = 0.05
        /// A value within this share of the channel's span from its lowest reads as at rest.
        public var nearFloor = 0.05
        /// The seconds over which the speed's change is measured, for the acceleration.
        public var accelerationWindow = 0.5
        /// At most this many samples of a channel are read, evenly spaced, so judging a long
        /// session stays quick.
        public var maximumSamples = 4000
        /// At least this many samples while moving, or the channel is not judged.
        public var minimumSamples = 8

        /// An engine speed's top lies in this range, in revolutions a minute.
        public var rpmTop: ClosedRange<Double> = 1500...20000
        /// The least correlation with the road speed while moving.
        public var rpmSpeedCorrelation = 0.25
        /// The greatest share of the moving samples at nought: an engine keeps turning.
        public var rpmStoppedWhileMoving = 0.1

        /// A throttle's top is at most this: a pedal's travel in per cent, or less.
        public var throttleTop = 110.0
        /// The least correlation with the acceleration.
        public var throttleAccelerationCorrelation = 0.3

        /// The least correlation with the deceleration, for a brake.
        public var brakeDecelerationCorrelation = 0.3
        /// The least share of the moving samples at rest: the brake is off most of a lap.
        public var brakeOffWhileMoving = 0.5

        /// A gear's values lie in this range: a logger may code reverse, neutral or park below
        /// nought.
        public var gearValues: ClosedRange<Double> = -5...10
        /// A gear takes at least this many different values.
        public var gearLeastValues = 3
        /// The least correlation with the road speed.
        public var gearSpeedCorrelation = 0.25

        /// At most this many channels are offered as likely for one attribute.
        public var limit = 3

        /// The least correlation, of either sign, between an accelerometer axis and the GPS's
        /// acceleration on an attribute's axis while moving, for the axis to be offered for it
        /// (#817). Of either sign because a logger may be mounted, or count, the other way round.
        public var axisCorrelation = 0.3
        /// An axis whose mean while moving lies in this range, in g, either sign…
        public var gravityMean: ClosedRange<Double> = 0.7...1.3
        /// …and that moves less than this, in g (standard deviation, smoothed), is the one gravity
        /// is on, and is offered for neither G attribute.
        public var gravitySpread = 0.25
        /// The points a second an axis is read at against the GPS.
        public var axisRate = 10.0
        /// From this correlation an axis is said to follow the car closely, and below
        /// `axisLoose` loosely: words in the menu, not a rank.
        public var axisClose = 0.8
        public var axisLoose = 0.5
        /// From this score a likely column is said to follow the car closely, and below
        /// `likelyLoose` loosely (#894): words in the menu, not a rank. A pedal or a pressure
        /// follows the speed's change less tightly than an accelerometer does the GPS.
        public var likelyClose = 0.7
        public var likelyLoose = 0.45

        public init() {}
    }

    /// How one channel moves with the car: what the ranking judges it by.
    public struct Behaviour: Hashable, Sendable {
        public var name: String
        public var lowest: Double
        public var highest: Double
        /// Correlation with the road speed while moving, −1…1; `nil` when it cannot be measured.
        public var speedCorrelation: Double?
        /// Correlation with the acceleration while moving: positive when it goes with gathering
        /// speed, negative when it goes with losing it.
        public var accelerationCorrelation: Double?
        /// The share of the moving samples that read nought.
        public var zeroWhileMoving: Double
        /// The share of the moving samples at the channel's lowest.
        public var restingWhileMoving: Double
        /// Every value is a whole number.
        public var isWhole: Bool
        /// How many different values it takes, up to a few more than a gearbox has.
        public var distinctValues: Int
    }

    /// The columns with no name likeliest to be `role`, best first; empty for an attribute that
    /// is not ranked, or when nothing behaves like it.
    public static func likely(
        for role: ChannelRole, in session: TelemetrySession, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> [String] {
        likely(in: session, thresholds: thresholds)[role] ?? []
    }

    /// Every ranked attribute's likely columns, measuring each channel once.
    public static func likely(
        in session: TelemetrySession, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> [ChannelRole: [String]] {
        likelyColumns(in: session, thresholds: thresholds).columns
    }

    /// Every ranked attribute's likely columns, best first, and what the column menu says beside
    /// each so that two or three for one attribute can be told apart (#894).
    public struct LikelyColumns: Hashable, Sendable {
        public var columns: [ChannelRole: [String]] = [:]
        /// By attribute, then by column: "goes with the car slowing closely · at rest 81% of the
        /// time moving". An accelerometer's axes have theirs from `note(for:as:)`, not here.
        public var notes: [ChannelRole: [String: String]] = [:]

        public init(columns: [ChannelRole: [String]] = [:], notes: [ChannelRole: [String: String]] = [:]) {
            self.columns = columns
            self.notes = notes
        }
    }

    /// `likely(in:)` with the menu's words for each column, measuring each channel once.
    public static func likelyColumns(
        in session: TelemetrySession, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> LikelyColumns {
        guard let speed = session[.speed] else { return LikelyColumns() }
        let behaviours = session.orderedChannels.filter { isUnnamed($0.role) }.compactMap {
            behaviour(of: $0, speed: speed, thresholds: thresholds)
        }
        let byName = Dictionary(behaviours.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var ranked = LikelyColumns()
        // An attribute the file itself names a column for is not a guess to be made (#921): an
        // archive says which of its channels is the RPM and still has others that move like one.
        // One the user mapped is still offered the likely ones, to choose again from.
        let given = rankedAttributes.filter { session.channels[$0] != nil && !session.mappedByUser.contains($0) }
        for role in rankedAttributes where !given.contains(role) {
            let names = rank(behaviours, for: role, thresholds: thresholds)
            guard !names.isEmpty else { continue }
            ranked.columns[role] = names
            ranked.notes[role] = names.reduce(into: [:]) { notes, name in
                if let channel = byName[name] { notes[name] = note(for: channel, as: role, thresholds: thresholds) }
            }
        }
        // The accelerometer's axes, judged against the GPS rather than the speed alone (#817).
        for (role, axes) in likelyAxes(in: session, thresholds: thresholds) { ranked.columns[role] = axes.map(\.name) }
        return ranked
    }

    /// What the column menu says beside a likely column (#894), as it says beside an axis (#817):
    /// how it moves with the car, and for a pedal or pressure how much of the time it is at rest.
    /// "goes with the car slowing closely · at rest 81% of the time moving". `nil` for an attribute
    /// that is not ranked, or a column that does not fit it.
    public static func note(
        for channel: Behaviour, as role: ChannelRole, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> String? {
        guard let score = score(channel, as: role, thresholds: thresholds) else { return nil }
        let how = score >= thresholds.likelyClose ? " closely" : score < thresholds.likelyLoose ? " loosely" : ""
        func share(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }
        switch role {
        case .rpm:
            let stopped = share(channel.zeroWhileMoving)
            return "rises and falls with the road speed\(how) · at nought \(stopped) of the time moving"
        case .throttle:
            return "goes with the car gathering speed\(how)"
        case .brake, .brakePressureFront, .brakePressureRear:
            return "goes with the car slowing\(how) · at rest \(share(channel.restingWhileMoving)) of the time moving"
        case .gear:
            return "\(channel.distinctValues) steps, rising with the road speed\(how)"
        default:
            return nil
        }
    }

    /// The behaviours that fit `role`, best first.
    public static func rank(
        _ behaviours: [Behaviour], for role: ChannelRole, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> [String] {
        let scored: [(name: String, score: Double)] = behaviours.compactMap { channel in
            score(channel, as: role, thresholds: thresholds).map { (channel.name, $0) }
        }
        return scored.sorted { $0.score > $1.score }.prefix(thresholds.limit).map(\.name)
    }

    /// How well `channel` fits `role`, higher is better; `nil` when it does not fit.
    static func score(_ channel: Behaviour, as role: ChannelRole, thresholds: LikelyThresholds) -> Double? {
        let span = channel.highest - channel.lowest
        guard span > 0 else { return nil }
        switch role {
        case .rpm:
            guard let correlation = channel.speedCorrelation, channel.lowest >= 0,
                thresholds.rpmTop.contains(channel.highest),
                correlation >= thresholds.rpmSpeedCorrelation,
                channel.zeroWhileMoving <= thresholds.rpmStoppedWhileMoving
            else { return nil }
            return correlation
        case .throttle:
            guard let correlation = channel.accelerationCorrelation, channel.lowest >= 0,
                channel.highest <= thresholds.throttleTop,
                correlation >= thresholds.throttleAccelerationCorrelation
            else { return nil }
            return correlation
        case .brake, .brakePressureFront, .brakePressureRear:
            guard let correlation = channel.accelerationCorrelation, channel.lowest >= 0,
                -correlation >= thresholds.brakeDecelerationCorrelation,
                channel.restingWhileMoving >= thresholds.brakeOffWhileMoving
            else { return nil }
            return -correlation
        case .gear:
            guard let correlation = channel.speedCorrelation, channel.isWhole,
                thresholds.gearValues.contains(channel.lowest), thresholds.gearValues.contains(channel.highest),
                channel.distinctValues >= thresholds.gearLeastValues,
                correlation >= thresholds.gearSpeedCorrelation
            else { return nil }
            return correlation
        default:
            return nil
        }
    }

    /// Measures how `channel` moves with `speed`; `nil` when too little of it was recorded while
    /// moving to say.
    public static func behaviour(
        of channel: Channel, speed: Channel, thresholds: LikelyThresholds = LikelyThresholds()
    ) -> Behaviour? {
        guard let lowest = channel.minValue, let highest = channel.maxValue, lowest.isFinite, highest.isFinite
        else { return nil }
        let step = max(1, channel.count / max(1, thresholds.maximumSamples))
        let half = thresholds.accelerationWindow / 2
        let zero = abs(highest) * thresholds.nearZero
        let floor = lowest + (highest - lowest) * thresholds.nearFloor
        var speeds: [Double] = []
        var accelerations: [Double] = []
        var values: [Double] = []
        var zeros = 0
        var resting = 0
        var distinct = Set<Double>()
        var isWhole = true
        for index in stride(from: 0, to: channel.count, by: step) {
            let value = channel.values[index]
            guard value.isFinite else { continue }
            if isWhole, value != value.rounded() { isWhole = false }
            if distinct.count <= 16 { distinct.insert(value) }
            let time = channel.times[index]
            guard let now = speed.value(at: time), now > thresholds.movingSpeed,
                let before = speed.value(at: time - half), let after = speed.value(at: time + half)
            else { continue }
            speeds.append(now)
            accelerations.append((after - before) / thresholds.accelerationWindow)
            values.append(value)
            if abs(value) <= zero { zeros += 1 }
            if value <= floor { resting += 1 }
        }
        guard values.count >= thresholds.minimumSamples else { return nil }
        let moving = Double(values.count)
        return Behaviour(
            name: channel.name, lowest: lowest, highest: highest,
            speedCorrelation: correlation(values, speeds),
            accelerationCorrelation: correlation(values, accelerations),
            zeroWhileMoving: Double(zeros) / moving, restingWhileMoving: Double(resting) / moving,
            isWhole: isWhole, distinctValues: distinct.count)
    }

    /// Pearson's correlation of two series of equal length; `nil` when either is flat.
    static func correlation(_ xs: [Double], _ ys: [Double]) -> Double? {
        let count = Double(xs.count)
        guard xs.count == ys.count, xs.count > 1 else { return nil }
        let meanX = xs.reduce(0, +) / count
        let meanY = ys.reduce(0, +) / count
        var sumXY = 0.0
        var sumXX = 0.0
        var sumYY = 0.0
        for (x, y) in zip(xs, ys) {
            sumXY += (x - meanX) * (y - meanY)
            sumXX += (x - meanX) * (x - meanX)
            sumYY += (y - meanY) * (y - meanY)
        }
        guard sumXX > 0, sumYY > 0 else { return nil }
        return sumXY / (sumXX * sumYY).squareRoot()
    }
}
