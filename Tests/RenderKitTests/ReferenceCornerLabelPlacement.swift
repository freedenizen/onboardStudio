// swiftlint:disable file_length
// Test-only, and not to be mended: the placement as it stood before #945 — `CornerLabelPlacement.swift`
// and `CornerLabelBend.swift` at 40aa726f, one after the other, with the types renamed. It holds
// every place tried against every stretch of the line, which is slow and plainly right, and
// `CornerLabelPlacementCostTests` holds the one the app uses to it. When where the numbers go is
// changed on purpose, this goes, and that suite's comparison with it.

import CoreGraphics
import Foundation

/// Where a track map writes each corner's number (#819): beside the line, on the outside of the
/// bend, and clear of the other numbers.
///
/// The numbers were centred on their apexes, so on a small map they sat on the line, and two
/// corners close together — a turn added between two others — wrote their numbers over each other.
///
/// Each number is tried at a ring of places around its apex, the outside of the bend first, then
/// round towards the inside, then further out: the first place that stays inside the map, clears
/// the line and clears every number placed before it is taken. When no place does all three — a
/// map too small for its numbers — the number goes where it clears the other numbers though it
/// touches the line, and failing that where it overlaps them least. A number is never left out:
/// a corner with no number would read as a turn the circuit does not have, and making the map or
/// its numbers bigger brings the room back.
struct ReferenceCornerLabelPlacement {
    /// The drawn line: each run is a stretch the car drove without leaving, in map space.
    let runs: [[CGPoint]]
    /// Half the stroked width of the line: a box must keep at least this far from its centre.
    let lineHalfWidth: Double
    /// Where the numbers may go: the map's own frame.
    let frame: CGRect
    /// The space kept between a number and the line, and between two numbers.
    let gap: Double

    /// Which way, from an apex, is the outside of its bend, as a unit vector; `nil` for an apex
    /// off the line.
    func outside(of apex: CGPoint) -> CGPoint? {
        // The nearest point of the line, and a point either side of it a little way along.
        var nearest: (run: Int, index: Int)?
        var nearestDistance = Double.infinity
        for (r, run) in runs.enumerated() {
            for (i, point) in run.enumerated() {
                let d = hypot(point.x - apex.x, point.y - apex.y)
                if d < nearestDistance {
                    nearest = (r, i)
                    nearestDistance = d
                }
            }
        }
        guard let nearest else { return nil }
        let run = runs[nearest.run]
        let reach = max(8 * gap, 12)
        func along(_ step: Int) -> CGPoint {
            var index = nearest.index
            var travelled = 0.0
            while travelled < reach, index + step >= 0, index + step < run.count {
                travelled += hypot(run[index + step].x - run[index].x, run[index + step].y - run[index].y)
                index += step
            }
            return run[index]
        }
        let before = along(-1)
        let after = along(1)
        let middle = CGPoint(x: (before.x + after.x) / 2, y: (before.y + after.y) / 2)
        let base = run[nearest.index]
        // The chord between the two points lies on the inside of the bend.
        var out = CGPoint(x: base.x - middle.x, y: base.y - middle.y)
        if hypot(out.x, out.y) < 0.5 {
            // Barely a bend: square to the line, away from the middle of the map.
            let travel = CGPoint(x: after.x - before.x, y: after.y - before.y)
            out = CGPoint(x: -travel.y, y: travel.x)
            let fromMiddle = CGPoint(x: base.x - frame.midX, y: base.y - frame.midY)
            if out.x * fromMiddle.x + out.y * fromMiddle.y < 0 { out = CGPoint(x: -out.x, y: -out.y) }
        }
        let length = hypot(out.x, out.y)
        guard length > 0 else { return CGPoint(x: 0, y: -1) }
        return CGPoint(x: out.x / length, y: out.y / length)
    }

    /// A box for each number, `sizes[i]` big, for the corner at `apexes[i]`, avoiding `obstacles`
    /// (the sector ticks' numbers) as well as each other.
    ///
    /// A number belongs to its own bend (#862): placed in turn order, a wide number could take the
    /// place beside the next turn, whose number then went to the next cheapest place — which could
    /// be beside another stretch of the outline, where it reads as a turn of that stretch. So each
    /// number is checked against its bend afterwards, and only when one stands nearer another part
    /// of the line than its own are the numbers placed again: those pushed off their bends first,
    /// so a number that had a choice cannot take the only place another had, and each held to its
    /// own bend. A layout in which every number already stood by its bend is returned as it was.
    func place(apexes: [CGPoint], sizes: [CGSize], obstacles: [CGRect] = []) -> [CGRect] {
        var placed = placeInTurnOrder(apexes: apexes, sizes: sizes, obstacles: obstacles)
        let line = Line(runs: runs, closing: 2 * lineHalfWidth + gap)
        let bends = zip(apexes, sizes).map { bend(at: $0, size: $1, on: line) }
        let astray = placed.indices.filter { !bends[$0].holds(placed[$0]) }
        guard !astray.isEmpty else { return placed }
        var taken = obstacles
        for index in astray + placed.indices.filter({ !astray.contains($0) }) {
            placed[index] = place(apexes[index], size: sizes[index], by: bends[index], avoiding: taken)
            taken.append(placed[index])
        }
        return placed
    }

    /// Each number in turn, at the cheapest place round its apex clear of the line and of the
    /// numbers before it: the placement of #819, which a layout keeps while every number stands
    /// by its own bend.
    func placeInTurnOrder(apexes: [CGPoint], sizes: [CGSize], obstacles: [CGRect] = []) -> [CGRect] {
        var placed: [CGRect] = []
        var taken = obstacles
        for (apex, size) in zip(apexes, sizes) {
            let box = place(apex, size: size, avoiding: taken)
            placed.append(box)
            taken.append(box)
        }
        return placed
    }

    /// The directions tried from an apex, in degrees from the outside of its bend, every 15° round
    /// either way towards the inside.
    static let turns: [Double] = [0] + stride(from: 15.0, through: 165, by: 15).flatMap { [$0, -$0] } + [180]

    private func place(_ apex: CGPoint, size: CGSize, avoiding taken: [CGRect]) -> CGRect {
        let out = outside(of: apex) ?? CGPoint(x: 0, y: -1)
        // Only the stretches of line near the apex can come near its number.
        let farthest = farthest(size)
        let nearby = ReferenceCornerLabelPlacement(
            runs: segments(near: apex.x - farthest...apex.x + farthest, apex.y - farthest...apex.y + farthest),
            lineHalfWidth: lineHalfWidth, frame: frame, gap: gap)
        let step = max(1, size.height / 6)
        func clearOfNumbers(_ box: CGRect) -> Bool {
            let pad = gap / 2
            return !taken.contains { $0.insetBy(dx: -pad, dy: -pad).intersects(box.insetBy(dx: -pad, dy: -pad)) }
        }
        func clearOfLine(_ box: CGRect) -> Bool { nearby.clearance(of: box) >= lineHalfWidth + gap / 2 }
        // Along each direction, the nearest place that passes `test`, and what it costs: its
        // distance, and a little for each step round from the outside of the bend.
        func best(where test: (CGRect) -> Bool) -> CGRect? {
            var choice: (box: CGRect, cost: Double)?
            for degrees in Self.turns {
                let angle = degrees * .pi / 180
                let direction = CGPoint(
                    x: out.x * cos(angle) - out.y * sin(angle), y: out.x * sin(angle) + out.y * cos(angle))
                let halfExtent = abs(direction.x) * size.width / 2 + abs(direction.y) * size.height / 2
                var distance = halfExtent
                while distance <= farthest {
                    let box = CGRect(
                        x: apex.x + direction.x * distance - size.width / 2,
                        y: apex.y + direction.y * distance - size.height / 2, width: size.width, height: size.height)
                    if frame.contains(box), test(box) {
                        let cost = distance + abs(degrees) / 30 * 0.25 * size.height
                        if cost < (choice?.cost ?? .infinity) { choice = (box, cost) }
                        break
                    }
                    distance += step
                }
            }
            return choice?.box
        }
        if let box = best(where: { clearOfLine($0) && clearOfNumbers($0) }) { return box }
        // No room for it clear of the line: clear of the other numbers, then wherever it overlaps
        // them least — but always written.
        if let box = best(where: clearOfNumbers) { return box }
        let fallback = CGRect(
            x: apex.x + out.x * (lineHalfWidth + gap + size.width / 2) - size.width / 2,
            y: apex.y + out.y * (lineHalfWidth + gap + size.height / 2) - size.height / 2, width: size.width,
            height: size.height)
        return best(where: { overlap($0, with: taken) < overlap(fallback, with: taken) }) ?? fallback
    }

    /// How far `box` is from the middle of the drawn line.
    func clearance(of box: CGRect) -> Double {
        var nearest = Double.infinity
        let margin = lineHalfWidth + gap
        let near = box.insetBy(dx: -margin, dy: -margin)
        for run in runs where run.count > 1 {
            for index in 1..<run.count {
                let a = run[index - 1]
                let b = run[index]
                // A segment nowhere near the box cannot bring the line any closer than the margin.
                guard Self.box(a, b).intersects(near) else { continue }
                nearest = min(nearest, Self.distance(from: a, to: b, box: box))
                if nearest == 0 { return 0 }
            }
        }
        return nearest
    }

    /// Each segment of the line that comes within `x` and `y`, as a run of its own.
    private func segments(near x: ClosedRange<Double>, _ y: ClosedRange<Double>) -> [[CGPoint]] {
        let area = CGRect(
            x: x.lowerBound, y: y.lowerBound, width: x.upperBound - x.lowerBound, height: y.upperBound - y.lowerBound)
        var found: [[CGPoint]] = []
        for run in runs where run.count > 1 {
            for index in 1..<run.count where Self.box(run[index - 1], run[index]).intersects(area) {
                found.append([run[index - 1], run[index]])
            }
        }
        return found
    }

    /// The rectangle a segment spans, a little wider so a straight one still has an area.
    static func box(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            .insetBy(dx: -0.5, dy: -0.5)
    }

    /// The area `box` shares with the boxes in `others`.
    private func overlap(_ box: CGRect, with others: [CGRect]) -> Double {
        others.reduce(0) { total, other in
            let shared = box.intersection(other)
            return total + (shared.isNull ? 0 : shared.width * shared.height)
        }
    }

    /// The distance from the segment `a`–`b` to `box`; 0 when it crosses it.
    static func distance(from a: CGPoint, to b: CGPoint, box: CGRect) -> Double {
        if box.contains(a) || box.contains(b) { return 0 }
        let corners = [
            CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY),
        ]
        for index in 0..<4 where segmentsCross(a, b, corners[index], corners[(index + 1) % 4]) { return 0 }
        var nearest = min(distance(of: a, to: box), distance(of: b, to: box))
        for corner in corners { nearest = min(nearest, distance(of: corner, toSegment: a, b)) }
        return nearest
    }

    static func distance(of point: CGPoint, to box: CGRect) -> Double {
        let dx = max(box.minX - point.x, 0, point.x - box.maxX)
        let dy = max(box.minY - point.y, 0, point.y - box.maxY)
        return hypot(dx, dy)
    }

    private static func distance(of point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1) : 0
        return hypot(a.x + t * dx - point.x, a.y + t * dy - point.y)
    }

    private static func segmentsCross(_ p1: CGPoint, _ p2: CGPoint, _ q1: CGPoint, _ q2: CGPoint) -> Bool {
        func side(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let d1 = side(q1, q2, p1)
        let d2 = side(q1, q2, p2)
        let d3 = side(p1, p2, q1)
        let d4 = side(p1, p2, q2)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }
}

/// A number by its own bend (#862).
extension ReferenceCornerLabelPlacement {
    /// The farthest from its apex a number's middle is looked for.
    func farthest(_ size: CGSize) -> Double { 4 * size.height + size.width + lineHalfWidth + gap }

    /// A number placed again by its own bend (#862): the nearest place round its apex that stays
    /// in the map, clears the line and the numbers placed before it and is no nearer another
    /// stretch than its bend; failing that, the same farther out on the outside of the bend; then
    /// one that touches the line; then where it overlaps the other numbers least. Never by another
    /// stretch while any place by its own bend is in the map.
    private func place(_ apex: CGPoint, size: CGSize, by bend: Bend, avoiding taken: [CGRect]) -> CGRect {
        let out = outside(of: apex) ?? CGPoint(x: 0, y: -1)
        let farthest = farthest(size)
        let step = max(1, size.height / 6)
        func clearOfNumbers(_ box: CGRect) -> Bool {
            let pad = gap / 2
            return !taken.contains { $0.insetBy(dx: -pad, dy: -pad).intersects(box.insetBy(dx: -pad, dy: -pad)) }
        }
        func clearOfLine(_ box: CGRect) -> Bool { bend.clears(box, by: lineHalfWidth + gap / 2) }
        // Every place tried, in the order of the first placement, with what it costs.
        func candidates(within reach: Double, turns: [Double], _ visit: (CGRect, Double) -> Bool) {
            for degrees in turns {
                let angle = degrees * .pi / 180
                let direction = CGPoint(
                    x: out.x * cos(angle) - out.y * sin(angle), y: out.x * sin(angle) + out.y * cos(angle))
                let halfExtent = abs(direction.x) * size.width / 2 + abs(direction.y) * size.height / 2
                var distance = halfExtent
                while distance <= reach {
                    let box = CGRect(
                        x: apex.x + direction.x * distance - size.width / 2,
                        y: apex.y + direction.y * distance - size.height / 2, width: size.width, height: size.height)
                    if frame.contains(box), visit(box, distance + abs(degrees) / 30 * 0.25 * size.height) { break }
                    distance += step
                }
            }
        }
        func best(within reach: Double, turns: [Double] = Self.turns, where test: (CGRect) -> Bool) -> CGRect? {
            var choice: (box: CGRect, cost: Double)?
            candidates(within: reach, turns: turns) { box, cost in
                guard test(box) else { return false }
                if cost < (choice?.cost ?? .infinity) { choice = (box, cost) }
                return true
            }
            return choice?.box
        }
        let outward = Self.turns.filter { abs($0) <= 90 }
        if let box = best(within: farthest, where: { clearOfLine($0) && clearOfNumbers($0) && bend.holds($0) }) {
            return box
        }
        if let box = best(
            within: 2 * farthest, turns: outward, where: { clearOfLine($0) && clearOfNumbers($0) && bend.holds($0) })
        {
            return box
        }
        if let box = best(within: farthest, where: { clearOfNumbers($0) && bend.holds($0) }) { return box }
        var least: CGRect?
        var leastShared = Double.infinity
        var leastCost = Double.infinity
        candidates(within: farthest, turns: Self.turns) { box, cost in
            guard bend.holds(box) else { return false }
            let shared = overlap(box, with: taken)
            if shared < leastShared || (shared == leastShared && cost < leastCost) {
                (least, leastShared, leastCost) = (box, shared, cost)
            }
            return false
        }
        if let least { return least }
        // No place in the map stands by the bend: where the first placement would put it.
        return place(apex, size: size, avoiding: taken)
    }
}

/// Which stretches of a track map's line are a corner's own bend (#862), so its number can be
/// kept beside them rather than beside another stretch that passes near.
extension ReferenceCornerLabelPlacement {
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
        let segments: [ReferenceBendSegment]
        /// The segments by the square of `cell` they cross, so a box looks only at those near it.
        let cell: Double
        let grid: [ReferenceBendCell: [Int]]
        /// The squares the segments cross, from the first to the last; `nil` when there are none.
        let extent: (x: ClosedRange<Int>, y: ClosedRange<Int>)?

        init(apex: CGPoint, nearest: Double, segments: [ReferenceBendSegment], cell: Double) {
            self.apex = apex
            self.nearest = nearest
            self.segments = segments
            self.cell = cell
            var grid: [ReferenceBendCell: [Int]] = [:]
            var extent: (x: ClosedRange<Int>, y: ClosedRange<Int>)?
            for (index, segment) in segments.enumerated() {
                // A point that did not project (not a number) has no square.
                guard let span = Self.cells(of: ReferenceCornerLabelPlacement.box(segment.a, segment.b), cell: cell)
                else {
                    continue
                }
                for x in span.x {
                    for y in span.y { grid[ReferenceBendCell(x: x, y: y), default: []].append(index) }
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
        private func segments(in area: CGRect, _ visit: (ReferenceBendSegment) -> Bool) {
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
                    for index in grid[ReferenceBendCell(x: x, y: y)] ?? [] where !visit(segments[index]) { return }
                }
            }
        }

        /// Whether `box` keeps at least `clearance` from the middle of the line.
        func clears(_ box: CGRect, by clearance: Double) -> Bool {
            var clear = true
            segments(in: box.insetBy(dx: -clearance, dy: -clearance)) { segment in
                clear = ReferenceCornerLabelPlacement.distance(from: segment.a, to: segment.b, box: box) >= clearance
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
            let bound = ReferenceCornerLabelPlacement.distance(of: apex, to: box) + nearest + 1
            let area = box.insetBy(dx: -bound, dy: -bound)
            var own = Double.infinity
            var other = Double.infinity
            segments(in: area) { segment in
                let distance = ReferenceCornerLabelPlacement.distance(from: segment.a, to: segment.b, box: box)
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
        var segments: [ReferenceBendSegment] = []
        for (r, run) in line.runs.enumerated() where run.count > 1 {
            for index in 1..<run.count where Self.box(run[index - 1], run[index]).intersects(area) {
                let own =
                    own(run[index - 1], at: line.travelled[r][index - 1], onRun: r)
                    || own(run[index], at: line.travelled[r][index], onRun: r)
                segments.append(ReferenceBendSegment(a: run[index - 1], b: run[index], own: own))
            }
        }
        return Bend(apex: apex, nearest: nearest, segments: segments, cell: max(4, size.height))
    }
}

/// A stretch of line by a corner, and whether it is the corner's own bend.
struct ReferenceBendSegment {
    let a: CGPoint
    let b: CGPoint
    let own: Bool
}

/// A square of a bend's grid.
struct ReferenceBendCell: Hashable {
    let x: Int
    let y: Int
}
