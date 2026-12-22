import CoreGraphics
import Foundation

/// Which stretches of a track map's line are a corner's own bend (#862), so its number can be
/// kept beside them rather than beside another stretch that passes near.
extension CornerLabelPlacement {
    /// A corner's bend: the stretches of line near its apex, each its own or another stretch's.
    ///
    /// A point of the line is the bend's own when, from a place where the line passes the apex,
    /// it is no more than twice as far along the line as it is straight from the apex: the line
    /// runs on from the bend, or round it, the far leg of a hairpin included. A stretch the line
    /// reaches only by going away and coming back — the other side of a narrow loop, a straight
    /// beside this one — is another's, however near it passes. Every lap of a trace that draws
    /// several passes the apex, so each lap's run through the bend is its own.
    struct Bend {
        let line: Line
        let apex: CGPoint
        /// How near the line comes to the apex: its own bend is never farther from a box than the
        /// apex is, plus this.
        let nearest: Double
        /// How much farther than `nearest` the line still passes the apex.
        let slack: Double
        /// For each run, how far along it are the points where it passes the apex, in order.
        let passes: [[Double]]
        /// Where a stretch has to come to be looked at.
        let area: CGRect
        /// The side of the squares in which a stretch has to have a place.
        let cell: Double

        /// The squares of `cell` that `rect` covers; `nil` when it is not a finite rectangle or is
        /// beyond where a square can be numbered.
        static func cells(of rect: CGRect, cell: Double) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            let edges = [rect.minX, rect.maxX, rect.minY, rect.maxY].map { floor($0 / cell) }
            let limit = Double(Int32.max)
            guard cell > 0, edges.allSatisfy({ $0.isFinite && abs($0) < limit }) else { return nil }
            return (Int(edges[0])...Int(edges[1]), Int(edges[2])...Int(edges[3]))
        }

        /// The squares `segment` crosses; `nil` when it is not by this corner, or did not project.
        private func cells(of segment: LineSegment) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            let box = CornerLabelPlacement.box(segment.a, segment.b)
            return box.intersects(area) ? Self.cells(of: box, cell: cell) : nil
        }

        /// Whether `box` keeps at least `clearance` from the middle of the line.
        func clears(_ box: CGRect, by clearance: Double) -> Bool {
            line.clears(box, by: clearance) { cells(of: $0) != nil }
        }

        /// Whether `box` stands by this bend: no nearer any other stretch of the line than it.
        func holds(_ box: CGRect) -> Bool {
            // With no line to stand by — a map with corners and nothing drawn — every place holds,
            // and the numbers stay where the first placement put them.
            guard nearest.isFinite else { return true }
            // The line where it passes the apex is the bend's own and no farther than `bound`, so
            // nothing farther can be nearer than the bend. What is nearest the box decides, so
            // only a stretch as near as the nearest yet is asked whose it is.
            let bound = CornerLabelPlacement.distance(of: apex, to: box) + nearest + 1
            var own = Double.infinity
            var other = Double.infinity
            line.segments(near: box, within: bound) { segment in
                let distance = line.distance(from: segment, to: box)
                if distance <= min(own, other), cells(of: segment) != nil {
                    if isOwn(segment) { own = distance } else { other = distance }
                }
                return min(own, other, bound)
            }
            let hasEdges = box.minX.isFinite && box.maxX.isFinite && box.minY.isFinite && box.maxY.isFinite
            guard hasEdges, min(own, other) <= bound else { return holdsBySquares(box, bound: bound) }
            return other >= own
        }

        /// `holds` when no stretch comes within `bound`, which takes an apex the drawn line does
        /// not reach — beside a point with none either side of it, or away from every stretch in
        /// `area` — or a box with no finite edge. The stretches in the squares round the box
        /// decide it then, as they always have.
        private func holdsBySquares(_ box: CGRect, bound: Double) -> Bool {
            var found: [(segment: LineSegment, cells: (x: ClosedRange<Int>, y: ClosedRange<Int>))] = []
            line.segments(near: box, within: .infinity) { segment in
                if let cells = cells(of: segment) { found.append((segment, cells)) }
                return .infinity
            }
            guard let left = found.map(\.cells.x.lowerBound).min(), let right = found.map(\.cells.x.upperBound).max(),
                let bottom = found.map(\.cells.y.lowerBound).min(), let top = found.map(\.cells.y.upperBound).max()
            else { return true }
            // An area reaching past the squares the line crosses, or with no finite edge, is cut
            // to them.
            func square(_ edge: Double, _ low: Int, _ high: Int) -> Int {
                let value = floor(edge / cell)
                return value.isNaN ? low : Int(min(max(value, Double(low)), Double(high)))
            }
            let around = box.insetBy(dx: -bound, dy: -bound)
            let (fromX, toX) = (square(around.minX, left, right), square(around.maxX, left, right))
            let (fromY, toY) = (square(around.minY, bottom, top), square(around.maxY, bottom, top))
            guard fromX <= toX, fromY <= toY else { return true }
            var own = Double.infinity
            var other = Double.infinity
            for (segment, cells) in found where cells.x.overlaps(fromX...toX) && cells.y.overlaps(fromY...toY) {
                let distance = line.distance(from: segment, to: box)
                if isOwn(segment) { own = min(own, distance) } else { other = min(other, distance) }
            }
            return other >= own
        }

        private func isOwn(_ segment: LineSegment) -> Bool {
            let travelled = line.travelled[segment.run]
            return isOwn(segment.a, at: travelled[segment.index - 1], onRun: segment.run)
                || isOwn(segment.b, at: travelled[segment.index], onRun: segment.run)
        }

        private func isOwn(_ point: CGPoint, at travelled: Double, onRun r: Int) -> Bool {
            let allowance = 2 * hypot(point.x - apex.x, point.y - apex.y) + nearest + slack
            let along = passes[r]
            guard let first = along.first, let last = along.last else { return false }
            // The first pass no farther back than the allowance: own when it is no farther on.
            var low = 0
            var high = along.count
            while low < high {
                let middle = (low + high) / 2
                if along[middle] < travelled - allowance { low = middle + 1 } else { high = middle }
            }
            if low < along.count, along[low] <= travelled + allowance { return true }
            // Round a loop, the nearest pass the other way is the first or the last.
            guard line.loop[r] != nil else { return false }
            return line.apart(travelled, first, onRun: r) <= allowance
                || line.apart(travelled, last, onRun: r) <= allowance
        }
    }

    /// The bend of the corner at `apex`, whose number is `size` big.
    func bend(at apex: CGPoint, size: CGSize, on line: Line) -> Bend {
        // Where the line passes the apex: every point as near it as the nearest, give or take the
        // width of the line — one on each lap of a trace that draws several.
        let nearest = line.nearestPoint(to: apex)?.distance ?? .infinity
        let slack = 2 * lineHalfWidth + gap
        // Every stretch that could be nearer a number than its bend: the number goes at most twice
        // `farthest` from the apex, and the bend passes the apex.
        let margin = 4 * farthest(size) + size.width + size.height
        return Bend(
            line: line, apex: apex, nearest: nearest, slack: slack,
            passes: nearest.isFinite ? line.passes(of: apex, within: nearest + slack) : [],
            area: CGRect(x: apex.x - margin, y: apex.y - margin, width: 2 * margin, height: 2 * margin),
            cell: max(4, size.height))
    }
}
