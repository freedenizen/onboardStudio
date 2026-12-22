import Foundation

extension CornerPicture {
    /// How the metres of a picture are laid out in a box, north up and `y` down, by one scale both ways.
    public struct Fit: Sendable, Equatable {
        /// Points on screen to the metre.
        public var scale: Double
        /// Where the lowest east and north of the picture is in the box.
        var origin: SIMD2<Double>
        var low: SIMD2<Double>

        public func place(_ point: SIMD2<Double>) -> SIMD2<Double> {
            origin + (point - low) * SIMD2(scale, -scale)
        }
    }

    /// The largest that everything drawn is with `padding` round it in a box of `size`, in the middle. Where it
    /// would lie over `corner`, the size of what is at the bottom left (the scale bar), it goes above that.
    public func fit(in size: SIMD2<Double>, padding: Double, clearing corner: SIMD2<Double> = .zero) -> Fit? {
        Self.fit(everyLine, in: size, padding: padding, clearing: corner)
    }

    static func fit(
        _ lines: [[SIMD2<Double>]], in size: SIMD2<Double>, padding: Double, clearing corner: SIMD2<Double> = .zero
    ) -> Fit? {
        guard let (low, high) = bounds(of: lines) else { return nil }
        let extent = high - low
        func fit(height: Double) -> Fit {
            let space = SIMD2(size.x, height) - 2 * padding
            let scale = max(0, min(space.x / max(extent.x, 1), space.y / max(extent.y, 1)))
            let origin = SIMD2(size.x - extent.x * scale, height + extent.y * scale) / 2
            return Fit(scale: scale, origin: origin, low: low)
        }
        let whole = fit(height: size.y)
        let isInTheWay = lines.joined().contains { point in
            let at = whole.place(point)
            return at.x < corner.x && at.y > size.y - corner.y
        }
        return isInTheWay ? fit(height: size.y - max(0, corner.y - padding)) : whole
    }
}
