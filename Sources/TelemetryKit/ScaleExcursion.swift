import Foundation

/// How much of a session a dial's or a bar's value spends beyond the ends of its scale (#789), and
/// for an engine speed, at its lowest while the car moves (#817).
///
/// A gauge bound to the wrong channel does not fail: it pins its needle at one end and draws on.
/// In the v0.39.0 review a tachometer bound to a brake pressure read nought at speed and ran past
/// its own top under braking, and nothing said so. Measured once per session and binding, never
/// per frame, and only ever used for words: it changes no value and no scale.
public struct ScaleExcursion: Hashable, Sendable {
    /// The value's lowest and highest in the session, in the numbers the scale is drawn in.
    public var lowest: Double
    public var highest: Double
    /// The share of the samples below the scale's lowest, and above its highest.
    public var shareBelow: Double
    public var shareAbove: Double
    /// The share of the samples taken while the car moves that read at the scale's lowest, or
    /// within the margin above it (#817); `nil` when it was not measured — the value is not one
    /// that turns while the car moves, or the session has no speed.
    public var shareAtLowestWhileMoving: Double?

    public init(
        lowest: Double, highest: Double, shareBelow: Double, shareAbove: Double,
        shareAtLowestWhileMoving: Double? = nil
    ) {
        self.lowest = lowest
        self.highest = highest
        self.shareBelow = shareBelow
        self.shareAbove = shareAbove
        self.shareAtLowestWhileMoving = shareAtLowestWhileMoving
    }

    /// When a value counts as off its scale.
    public struct Thresholds: Hashable, Sendable {
        /// More than this share of the session past one end is worth a word; a needle that
        /// touches the top for a moment at the redline is not.
        public var share = 0.05
        /// A value this share of the scale's span past an end still counts as on it, so a dial
        /// fitted to the data's own top is not flagged for rounding.
        public var margin = 0.02
        /// At most this many samples are read, evenly spaced, so a long session stays quick.
        public var maximumSamples = 20000

        /// The second sign of a wrong channel (#817): a value that never rests while the car
        /// moves — an engine speed — reading at its scale's lowest for more than this share of
        /// the time the car moves. A tachometer bound to a brake pressure sits at nought down
        /// every straight, and runs past its top too rarely to count.
        public var atLowestShare = 0.2
        /// A value within this share of the scale's span above its lowest counts as at it.
        public var atLowestMargin = 0.02
        /// The car is moving above this, in metres per second.
        public var movingSpeed = 5.0
        /// The attributes that never rest while the car moves, so reading at the lowest of the
        /// scale then says the channel is not that attribute. Not the throttle, the brake or the
        /// clutch, whose rest is nought.
        public var turningWhileMoving: Set<ChannelRole> = [.rpm]

        public init() {}
    }

    /// Whether the value is past its scale, or at rest where it never rests, for more of the
    /// session than `thresholds` allow.
    public func isOffScale(_ thresholds: Thresholds = Thresholds()) -> Bool {
        isAbove(thresholds) || isBelow(thresholds) || isAtLowestWhileMoving(thresholds)
    }

    /// At the scale's lowest for more of the time the car moves than `thresholds` allow (#817).
    public func isAtLowestWhileMoving(_ thresholds: Thresholds = Thresholds()) -> Bool {
        (shareAtLowestWhileMoving ?? 0) > thresholds.atLowestShare
    }

    /// Past one end of the scale, rather than only at rest at its lowest.
    public func isPastAnEnd(_ thresholds: Thresholds = Thresholds()) -> Bool {
        isAbove(thresholds) || isBelow(thresholds)
    }

    /// Past the top for more of the session than `thresholds` allow.
    public func isAbove(_ thresholds: Thresholds = Thresholds()) -> Bool { shareAbove > thresholds.share }

    /// Below the bottom for more of the session than `thresholds` allow.
    public func isBelow(_ thresholds: Thresholds = Thresholds()) -> Bool { shareBelow > thresholds.share }

    /// Measures `values` against `scale`; `nil` when there are none, or the scale has no span.
    public static func measure(
        _ values: [Double], scale: ClosedRange<Double>, thresholds: Thresholds = Thresholds()
    ) -> ScaleExcursion? {
        let span = scale.upperBound - scale.lowerBound
        guard span > 0, span.isFinite, !values.isEmpty else { return nil }
        let allowance = span * thresholds.margin
        let step = max(1, values.count / max(1, thresholds.maximumSamples))
        var counted = 0
        var below = 0
        var above = 0
        var lowest = Double.infinity
        var highest = -Double.infinity
        for index in stride(from: 0, to: values.count, by: step) {
            let value = values[index]
            guard value.isFinite else { continue }
            counted += 1
            lowest = min(lowest, value)
            highest = max(highest, value)
            if value < scale.lowerBound - allowance { below += 1 }
            if value > scale.upperBound + allowance { above += 1 }
        }
        guard counted > 0 else { return nil }
        return ScaleExcursion(
            lowest: lowest, highest: highest,
            shareBelow: Double(below) / Double(counted), shareAbove: Double(above) / Double(counted))
    }

    /// The share of `values`, at `times`, that read at `scale`'s lowest or within the margin above
    /// it while `speed` is above the moving threshold; `nil` when the car never moves.
    public static func shareAtLowestWhileMoving(
        _ values: [Double], times: [Double], speed: Channel, scale: ClosedRange<Double>,
        thresholds: Thresholds = Thresholds()
    ) -> Double? {
        let span = scale.upperBound - scale.lowerBound
        guard span > 0, span.isFinite, values.count == times.count, !values.isEmpty else { return nil }
        let ceiling = scale.lowerBound + span * thresholds.atLowestMargin
        let step = max(1, values.count / max(1, thresholds.maximumSamples))
        var moving = 0
        var resting = 0
        for index in stride(from: 0, to: values.count, by: step) {
            let value = values[index]
            guard value.isFinite, let now = speed.value(at: times[index]), now > thresholds.movingSpeed else {
                continue
            }
            moving += 1
            if value <= ceiling { resting += 1 }
        }
        return moving > 0 ? Double(resting) / Double(moving) : nil
    }
}
