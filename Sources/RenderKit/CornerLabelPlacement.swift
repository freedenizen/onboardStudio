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
struct CornerLabelPlacement {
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
    func outside(of apex: CGPoint) -> CGPoint? { outside(of: apex, on: indexedLine()) }

    private func outside(of apex: CGPoint, on line: Line) -> CGPoint? {
        // The nearest point of the line, and a point either side of it a little way along.
        guard let nearest = line.nearestPoint(to: apex) else { return nil }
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
        place(apexes: apexes, sizes: sizes, obstacles: obstacles, on: indexedLine())
    }

    /// The line indexed for one placement, which every number and every place tried shares (#945).
    func indexedLine() -> Line { Line(runs: runs, closing: 2 * lineHalfWidth + gap) }

    /// `place(apexes:sizes:obstacles:)` on a line already indexed.
    func place(apexes: [CGPoint], sizes: [CGSize], obstacles: [CGRect], on line: Line) -> [CGRect] {
        var placed = placeInTurnOrder(apexes: apexes, sizes: sizes, obstacles: obstacles, on: line)
        let bends = zip(apexes, sizes).map { bend(at: $0, size: $1, on: line) }
        let astray = placed.indices.filter { !bends[$0].holds(placed[$0]) }
        guard !astray.isEmpty else { return placed }
        var taken = obstacles
        for index in astray + placed.indices.filter({ !astray.contains($0) }) {
            placed[index] = place(apexes[index], size: sizes[index], by: bends[index], avoiding: taken, on: line)
            taken.append(placed[index])
        }
        return placed
    }

    /// Each number in turn, at the cheapest place round its apex clear of the line and of the
    /// numbers before it: the placement of #819, which a layout keeps while every number stands
    /// by its own bend.
    func placeInTurnOrder(apexes: [CGPoint], sizes: [CGSize], obstacles: [CGRect] = []) -> [CGRect] {
        placeInTurnOrder(apexes: apexes, sizes: sizes, obstacles: obstacles, on: indexedLine())
    }

    private func placeInTurnOrder(apexes: [CGPoint], sizes: [CGSize], obstacles: [CGRect], on line: Line) -> [CGRect] {
        var placed: [CGRect] = []
        var taken = obstacles
        for (apex, size) in zip(apexes, sizes) {
            let box = place(apex, size: size, avoiding: taken, on: line)
            placed.append(box)
            taken.append(box)
        }
        return placed
    }

    /// The directions tried from an apex, in degrees from the outside of its bend, every 15° round
    /// either way towards the inside.
    static let turns: [Double] = [0] + stride(from: 15.0, through: 165, by: 15).flatMap { [$0, -$0] } + [180]

    private func place(_ apex: CGPoint, size: CGSize, avoiding taken: [CGRect], on line: Line) -> CGRect {
        let out = outside(of: apex, on: line) ?? CGPoint(x: 0, y: -1)
        // Only the stretches of line within `farthest` of the apex count, though a box at the far
        // end of its direction reaches past them: a stretch it touches out there never moved it.
        let farthest = farthest(size)
        let first = CGPoint(x: apex.x - farthest, y: apex.y - farthest)
        let area = CGRect(
            x: first.x, y: first.y, width: apex.x + farthest - first.x, height: apex.y + farthest - first.y)
        let step = max(1, size.height / 6)
        func clearOfNumbers(_ box: CGRect) -> Bool {
            let pad = gap / 2
            return !taken.contains { $0.insetBy(dx: -pad, dy: -pad).intersects(box.insetBy(dx: -pad, dy: -pad)) }
        }
        func clearOfLine(_ box: CGRect) -> Bool {
            line.clears(box, by: lineHalfWidth + gap / 2) { Self.box($0.a, $0.b).intersects(area) }
        }
        // Along each direction, the nearest place that passes `test`, and what it costs: its
        // distance, and a little for each step round from the outside of the bend.
        func best(where test: (CGRect) -> Bool) -> CGRect? {
            var choice: (box: CGRect, cost: Double)?
            for degrees in Self.turns {
                let angle = degrees * .pi / 180
                let direction = CGPoint(
                    x: out.x * cos(angle) - out.y * sin(angle), y: out.x * sin(angle) + out.y * cos(angle))
                let halfExtent = abs(direction.x) * size.width / 2 + abs(direction.y) * size.height / 2
                let round = abs(degrees) / 30 * 0.25 * size.height
                var distance = halfExtent
                // Farther out only costs more, so a direction ends where it can no longer win.
                while distance <= farthest, distance + round < (choice?.cost ?? .infinity) {
                    let box = CGRect(
                        x: apex.x + direction.x * distance - size.width / 2,
                        y: apex.y + direction.y * distance - size.height / 2, width: size.width, height: size.height)
                    if frame.contains(box), test(box) {
                        choice = (box, distance + round)
                        break
                    }
                    distance += step
                }
            }
            return choice?.box
        }
        if let box = best(where: { clearOfNumbers($0) && clearOfLine($0) }) { return box }
        // No room for it clear of the line: clear of the other numbers, then wherever it overlaps
        // them least — but always written.
        if let box = best(where: clearOfNumbers) { return box }
        let fallback = CGRect(
            x: apex.x + out.x * (lineHalfWidth + gap + size.width / 2) - size.width / 2,
            y: apex.y + out.y * (lineHalfWidth + gap + size.height / 2) - size.height / 2, width: size.width,
            height: size.height)
        return best(where: { overlap($0, with: taken) < overlap(fallback, with: taken) }) ?? fallback
    }

    /// How far `box` is from the middle of the drawn line; infinite when no stretch is near it.
    func clearance(of box: CGRect) -> Double {
        let line = indexedLine()
        let margin = lineHalfWidth + gap
        let near = box.insetBy(dx: -margin, dy: -margin)
        var nearest = Double.infinity
        // A segment within the margin by its rectangle, which is wider than it by a half.
        line.segments(near: box, within: 2 * margin + 1) { segment in
            // A segment nowhere near the box cannot bring the line any closer than the margin.
            if Self.box(segment.a, segment.b).intersects(near) {
                nearest = min(nearest, line.distance(from: segment, to: box))
            }
            return nearest == 0 ? nil : min(nearest, 2 * margin + 1)
        }
        return nearest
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
extension CornerLabelPlacement {
    /// The farthest from its apex a number's middle is looked for.
    func farthest(_ size: CGSize) -> Double { 4 * size.height + size.width + lineHalfWidth + gap }

    /// A number placed again by its own bend (#862): the nearest place round its apex that stays
    /// in the map, clears the line and the numbers placed before it and is no nearer another
    /// stretch than its bend; failing that, the same farther out on the outside of the bend; then
    /// one that touches the line; then where it overlaps the other numbers least. Never by another
    /// stretch while any place by its own bend is in the map.
    private func place(
        _ apex: CGPoint, size: CGSize, by bend: Bend, avoiding taken: [CGRect], on line: Line
    ) -> CGRect {
        let out = outside(of: apex, on: line) ?? CGPoint(x: 0, y: -1)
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
                // Farther out only costs more, so a direction ends where it can no longer win.
                guard cost < (choice?.cost ?? .infinity) else { return true }
                guard test(box) else { return false }
                choice = (box, cost)
                return true
            }
            return choice?.box
        }
        let outward = Self.turns.filter { abs($0) <= 90 }
        if let box = best(within: farthest, where: { clearOfNumbers($0) && clearOfLine($0) && bend.holds($0) }) {
            return box
        }
        if let box = best(
            within: 2 * farthest, turns: outward, where: { clearOfNumbers($0) && clearOfLine($0) && bend.holds($0) })
        {
            return box
        }
        if let box = best(within: farthest, where: { clearOfNumbers($0) && bend.holds($0) }) { return box }
        var least: CGRect?
        var leastShared = Double.infinity
        var leastCost = Double.infinity
        candidates(within: farthest, turns: Self.turns) { box, cost in
            let shared = overlap(box, with: taken)
            if shared < leastShared || (shared == leastShared && cost < leastCost), bend.holds(box) {
                (least, leastShared, leastCost) = (box, shared, cost)
            }
            return false
        }
        if let least { return least }
        // No place in the map stands by the bend: where the first placement would put it.
        return place(apex, size: size, avoiding: taken, on: line)
    }
}
