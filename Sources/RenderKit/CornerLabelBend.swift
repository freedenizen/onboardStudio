import CoreGraphics
import Foundation

/// Which stretches of a track map's line are a corner's own bend (#862), so its number can be
/// kept beside them rather than beside another stretch that passes near.
extension CornerLabelPlacement {
    /// The line's runs with how far along each run every point lies, so a corner can tell its own
    /// bend from another stretch that passes near it.
    struct Line {
        let runs: [[CGPoint]]
        /// For each run, the distance along it of each of its points.
        let travelled: [[Double]]
        /// For each run, its length when it closes on itself (a lap drawn end to end), else `nil`.
        let loop: [Double?]

        init(runs: [[CGPoint]], closing: Double) {
            self.runs = runs
            var travelled: [[Double]] = []
            var loop: [Double?] = []
            for run in runs {
                var along = [0.0]
                along.reserveCapacity(run.count)
                for index in run.indices.dropFirst() {
                    along.append(
                        along[index - 1] + hypot(run[index].x - run[index - 1].x, run[index].y - run[index - 1].y))
                }
                travelled.append(along)
                if let first = run.first, let last = run.last, run.count > 2,
                    hypot(last.x - first.x, last.y - first.y) <= closing
                {
                    loop.append((along.last ?? 0) + hypot(last.x - first.x, last.y - first.y))
                } else {
                    loop.append(nil)
                }
            }
            self.travelled = travelled
            self.loop = loop
        }

        /// How far apart, along run `run`, two distances into it are.
        func apart(_ a: Double, _ b: Double, onRun run: Int) -> Double {
            let straight = abs(a - b)
            guard let length = loop[run] else { return straight }
            return min(straight, length - straight)
        }
    }

    /// A corner's bend: the stretches of line near its apex, each marked as its own or another
    /// stretch's.
    ///
    /// A point of the line is the bend's own when, from a place where the line passes the apex,
    /// it is no more than twice as far along the line as it is straight from the apex: the line
    /// runs on from the bend, or round it, the far leg of a hairpin included. A stretch the line
    /// reaches only by going away and coming back — the other side of a narrow loop, a straight
    /// beside this one — is another's, however near it passes. Every lap of a trace that draws
    /// several passes the apex, so each lap's run through the bend is its own.
    struct Bend {
        let apex: CGPoint
        /// How near the line comes to the apex: its own bend is never farther from a box than the
        /// apex is, plus this.
        let nearest: Double
        let segments: [BendSegment]
        /// The segments by the square of `cell` they cross, so a box looks only at those near it.
        let cell: Double
        let grid: [BendCell: [Int]]
        /// The squares the segments cross, from the first to the last; `nil` when there are none.
        let extent: (x: ClosedRange<Int>, y: ClosedRange<Int>)?

        init(apex: CGPoint, nearest: Double, segments: [BendSegment], cell: Double) {
            self.apex = apex
            self.nearest = nearest
            self.segments = segments
            self.cell = cell
            var grid: [BendCell: [Int]] = [:]
            var extent: (x: ClosedRange<Int>, y: ClosedRange<Int>)?
            for (index, segment) in segments.enumerated() {
                // A point that did not project (not a number) has no square.
                guard let span = Self.cells(of: CornerLabelPlacement.box(segment.a, segment.b), cell: cell) else {
                    continue
                }
                for x in span.x {
                    for y in span.y { grid[BendCell(x: x, y: y), default: []].append(index) }
                }
                extent =
                    extent.map {
                        (
                            min($0.x.lowerBound, span.x.lowerBound)...max($0.x.upperBound, span.x.upperBound),
                            min($0.y.lowerBound, span.y.lowerBound)...max($0.y.upperBound, span.y.upperBound)
                        )
                    } ?? span
            }
            self.grid = grid
            self.extent = extent
        }

        /// The squares of `cell` that `rect` covers; `nil` when it is not a finite rectangle or is
        /// beyond where a square can be numbered.
        static func cells(of rect: CGRect, cell: Double) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            let edges = [rect.minX, rect.maxX, rect.minY, rect.maxY].map { floor($0 / cell) }
            let limit = Double(Int32.max)
            guard cell > 0, edges.allSatisfy({ $0.isFinite && abs($0) < limit }) else { return nil }
            return (Int(edges[0])...Int(edges[1]), Int(edges[2])...Int(edges[3]))
        }

        /// The segments in the cells `area` covers, some more than once.
        private func segments(in area: CGRect, _ visit: (BendSegment) -> Bool) {
            guard let extent else { return }
            // Only the squares a segment crosses: an area reaching past them, or with no finite
            // edge, is cut to them.
            func clamped(_ value: Double, to range: ClosedRange<Int>) -> Double {
                value.isNaN
                    ? Double(range.lowerBound) : min(max(value, Double(range.lowerBound)), Double(range.upperBound))
            }
            let first = (
                x: Int(clamped(floor(area.minX / cell), to: extent.x)),
                y: Int(clamped(floor(area.minY / cell), to: extent.y))
            )
            let last = (
                x: Int(clamped(floor(area.maxX / cell), to: extent.x)),
                y: Int(clamped(floor(area.maxY / cell), to: extent.y))
            )
            guard first.x <= last.x, first.y <= last.y else { return }
            for x in first.x...last.x {
                for y in first.y...last.y {
                    for index in grid[BendCell(x: x, y: y)] ?? [] where !visit(segments[index]) { return }
                }
            }
        }

        /// Whether `box` keeps at least `clearance` from the middle of the line.
        func clears(_ box: CGRect, by clearance: Double) -> Bool {
            var clear = true
            segments(in: box.insetBy(dx: -clearance, dy: -clearance)) { segment in
                clear = CornerLabelPlacement.distance(from: segment.a, to: segment.b, box: box) >= clearance
                return clear
            }
            return clear
        }

        /// Whether `box` stands by this bend: no nearer any other stretch of the line than it.
        func holds(_ box: CGRect) -> Bool {
            // With no line to stand by — a map with corners and nothing drawn — every place holds,
            // and the numbers stay where the first placement put them.
            guard extent != nil, nearest.isFinite else { return true }
            // The line where it passes the apex is the bend's own and no farther than `bound`, so
            // nothing farther can be nearer than the bend.
            let bound = CornerLabelPlacement.distance(of: apex, to: box) + nearest + 1
            let area = box.insetBy(dx: -bound, dy: -bound)
            var own = Double.infinity
            var other = Double.infinity
            segments(in: area) { segment in
                let distance = CornerLabelPlacement.distance(from: segment.a, to: segment.b, box: box)
                if segment.own { own = min(own, distance) } else { other = min(other, distance) }
                return true
            }
            return other >= own
        }
    }

    /// The bend of the corner at `apex`, whose number is `size` big.
    func bend(at apex: CGPoint, size: CGSize, on line: Line) -> Bend {
        // Where the line passes the apex: every point as near it as the nearest, give or take the
        // width of the line — one on each lap of a trace that draws several.
        var nearest = Double.infinity
        for run in line.runs {
            for point in run { nearest = min(nearest, hypot(point.x - apex.x, point.y - apex.y)) }
        }
        let slack = 2 * lineHalfWidth + gap
        var passes: [[Double]] = Array(repeating: [], count: line.runs.count)
        for (r, run) in line.runs.enumerated() {
            for (i, point) in run.enumerated() where hypot(point.x - apex.x, point.y - apex.y) <= nearest + slack {
                passes[r].append(line.travelled[r][i])
            }
        }
        func own(_ point: CGPoint, at travelled: Double, onRun r: Int) -> Bool {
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
        // Every stretch that could be nearer a number than its bend: the number goes at most twice
        // `farthest` from the apex, and the bend passes the apex.
        let margin = 4 * farthest(size) + size.width + size.height
        let area = CGRect(x: apex.x - margin, y: apex.y - margin, width: 2 * margin, height: 2 * margin)
        var segments: [BendSegment] = []
        for (r, run) in line.runs.enumerated() where run.count > 1 {
            for index in 1..<run.count where Self.box(run[index - 1], run[index]).intersects(area) {
                let own =
                    own(run[index - 1], at: line.travelled[r][index - 1], onRun: r)
                    || own(run[index], at: line.travelled[r][index], onRun: r)
                segments.append(BendSegment(a: run[index - 1], b: run[index], own: own))
            }
        }
        return Bend(apex: apex, nearest: nearest, segments: segments, cell: max(4, size.height))
    }
}

/// A stretch of line by a corner, and whether it is the corner's own bend.
struct BendSegment {
    let a: CGPoint
    let b: CGPoint
    let own: Bool
}

/// A square of a bend's grid.
struct BendCell: Hashable {
    let x: Int
    let y: Int
}
