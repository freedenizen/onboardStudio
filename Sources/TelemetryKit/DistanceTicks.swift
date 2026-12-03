import Foundation

/// Where a distance axis puts its marks, so that they are round in the unit shown.
public enum DistanceTicks {
    /// The marks across `span` (metres), as positions in metres that are round numbers of the unit
    /// shown: every 500 or 1,000 ft, not every kilometre written in feet. The charts chose their
    /// own marks in metres and the labels converted them, which gave 3,281, 6,562 and 9,843 (#669).
    ///
    /// `metresPerUnit` is 1 for metres and 0.3048 for feet; about `target` marks are made, at a
    /// step of 1, 2 or 5 times a power of ten.
    ///
    /// `inset`, a fraction of the span, keeps the marks that far from either end, so a label
    /// centred on a mark at the very edge of a narrow chart is not cut short (#760).
    public static func positions(
        in span: ClosedRange<Double>, metresPerUnit: Double, target: Int = 6, inset: Double = 0
    ) -> [Double] {
        guard metresPerUnit > 0, target > 0 else { return [] }
        if inset > 0 {
            // The marks of the span within, so a step is chosen for the room the labels have.
            let margin = (span.upperBound - span.lowerBound) * min(inset, 0.45)
            return positions(
                in: (span.lowerBound + margin)...(span.upperBound - margin), metresPerUnit: metresPerUnit,
                target: target)
        }
        let lower = span.lowerBound / metresPerUnit
        let upper = span.upperBound / metresPerUnit
        guard upper > lower, (upper - lower).isFinite else { return [] }
        let rough = (upper - lower) / Double(target)
        let magnitude = pow(10, floor(log10(rough)))
        let step = [1.0, 2, 5, 10].map { $0 * magnitude }.first { $0 >= rough } ?? 10 * magnitude
        var marks: [Double] = []
        var index = (lower / step).rounded(.up)
        while index * step <= upper + step * 1e-9 {
            marks.append(index * step * metresPerUnit)
            index += 1
        }
        return marks
    }

    /// The longest round length — 1, 2 or 5 times a power of ten in the unit shown — no longer than
    /// `metres`, in metres: what a map's scale bar measures (#760). 0 for nothing to measure.
    public static func scaleLength(atMost metres: Double, metresPerUnit: Double) -> Double {
        guard metresPerUnit > 0, metres.isFinite, metres > 0 else { return 0 }
        let inUnit = metres / metresPerUnit
        let magnitude = pow(10, floor(log10(inUnit)))
        let step = [5.0, 2, 1].map { $0 * magnitude }.first { $0 <= inUnit * (1 + 1e-9) } ?? magnitude
        return step * metresPerUnit
    }
}
