import Foundation

/// How much of a session a dial's or a bar's value spends beyond the ends of its scale (#789).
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

    public init(lowest: Double, highest: Double, shareBelow: Double, shareAbove: Double) {
        self.lowest = lowest
        self.highest = highest
        self.shareBelow = shareBelow
        self.shareAbove = shareAbove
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

        public init() {}
    }

    /// Whether the value is past its scale for more of the session than `thresholds` allow.
    public func isOffScale(_ thresholds: Thresholds = Thresholds()) -> Bool {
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
}
