import Foundation

/// The speed through one corner, the lap against its reference (#760): what the Walkthrough draws
/// beside the corner's lines, with an axis of distance from the reference's apex — negative before
/// it, as the brake points are measured — and one of speed.
public struct CornerSpeedTrace: Sendable, Hashable {
    public struct Point: Sendable, Hashable {
        /// Metres from the reference's apex along the reference lap; negative before it.
        public var fromApex: Double
        /// m/s.
        public var speed: Double
    }

    /// The brake point and the slowest point, as the analysis measured them: nothing new is measured.
    public struct Mark: Sendable, Hashable {
        public var kind: CornerSpeedMark
        public var isReference: Bool
        /// Metres from the apex of the lap's own corner; negative before it, as brake points are said.
        public var fromApex: Double
        /// m/s.
        public var speed: Double
    }

    public var lap: [Point]
    public var reference: [Point]
    /// Each lap's brake point (when it braked) and slowest point.
    public var marks: [Mark]
    /// The session's other laps, by distance as the corner's lines draw them.
    public var others: [[Point]]
    /// Metres from the apex the trace covers: the braking into the corner to a little past its end.
    public var span: ClosedRange<Double>

    /// The stretch the corner's lines cover too: `margin` metres before the braking (or the corner,
    /// whichever comes first) to `margin` after the corner, every `step` metres.
    public init(
        analysis: CoachingAnalysis, comparison: CornerComparison, others: [LapProfile] = [], margin: Double = 80,
        step: Double = 2
    ) {
        let corner = comparison.reference.corner
        let apex = corner.apexDistance
        let from = max(0, min(comparison.reference.phaseStart, corner.startDistance) - margin)
        let to = max(from, min(analysis.reference.lengthMeters, corner.endDistance + margin))
        var lap: [Point] = []
        var reference: [Point] = []
        var otherLines = Array(repeating: [Point](), count: others.count)
        var distance = from
        while distance <= to + 1e-9 {
            if let speed = analysis.reference.value(of: .speed, atDistance: distance) {
                reference.append(Point(fromApex: distance - apex, speed: speed))
            }
            let onLap = analysis.delta.lapDistance(atReferenceDistance: distance)
            if let speed = analysis.lap.value(of: .speed, atDistance: onLap) {
                lap.append(Point(fromApex: distance - apex, speed: speed))
            }
            for (index, other) in others.enumerated() {
                if let speed = other.value(of: .speed, atDistance: distance) {
                    otherLines[index].append(Point(fromApex: distance - apex, speed: speed))
                }
            }
            distance += step
        }
        var marks: [Mark] = []
        for (metrics, profile, isReference) in [
            (comparison.reference, analysis.reference, true), (comparison.lap, analysis.lap, false),
        ] {
            let ownApex = metrics.corner.apexDistance
            if let brake = metrics.brakePointMeters,
                let speed = profile.value(of: .speed, atDistance: ownApex - brake)
            {
                marks.append(Mark(kind: .brakePoint, isReference: isReference, fromApex: -brake, speed: speed))
            }
            let slowest = metrics.minimumSpeedMeters
            marks.append(Mark(kind: .slowest, isReference: isReference, fromApex: slowest, speed: metrics.minimumSpeed))
        }
        self.lap = lap
        self.reference = reference
        self.marks = marks.filter { (from - apex...to - apex).contains($0.fromApex) }
        self.others = otherLines
        span = (from - apex)...(to - apex)
    }

    /// Whether there is any speed to draw: a profile without a speed channel has none.
    public var isEmpty: Bool { lap.isEmpty && reference.isEmpty }
}

/// Which point of a corner a `CornerSpeedTrace.Mark` is.
public enum CornerSpeedMark: Sendable, Hashable {
    case brakePoint, slowest
}
