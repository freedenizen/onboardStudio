import CoreGraphics
import Foundation

/// The drawn line, indexed once for a placement so that a place tried for a number looks only at
/// the stretches that could decide it (#945).
extension CornerLabelPlacement {
    /// The line's runs with how far along each run every point lies, so a corner can tell its own
    /// bend from another stretch that passes near it, and the stretches gathered into groups.
    ///
    /// Neighbouring points are gathered eight to a group, the groups two by two into larger ones,
    /// up to one for the whole line, each knowing the rectangle it fills. A group whose rectangle
    /// is farther than what is asked for is passed over whole. A trace has many points to a pixel
    /// and lays its laps on one another; held against every segment near it, each of the hundreds
    /// of places tried for a number cost more than drawing the map.
    ///
    /// Passing over never changes an answer: what is left out is farther, by more than any
    /// rounding (`slop`), than what decides it, and what is looked at is measured as it always was.
    struct Line {
        let runs: [[CGPoint]]
        /// For each run, the distance along it of each of its points.
        let travelled: [[Double]]
        /// For each run, its length when it closes on itself (a lap drawn end to end), else `nil`.
        let loop: [Double?]
        /// The groups, each before the ones inside it.
        private let groups: [LineGroup]
        /// What placing the numbers on this line has cost, for the test that holds it.
        let work = LineWork()

        private static let pointsInGroup = 8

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
            groups = Self.gathered(runs)
        }

        /// How far apart, along run `run`, two distances into it are.
        func apart(_ a: Double, _ b: Double, onRun run: Int) -> Double {
            let straight = abs(a - b)
            guard let length = loop[run] else { return straight }
            return min(straight, length - straight)
        }

        // MARK: Groups

        private static func gathered(_ runs: [[CGPoint]]) -> [LineGroup] {
            var smallest: [LineGroup] = []
            for (r, run) in runs.enumerated() where !run.isEmpty {
                for first in stride(from: 0, to: max(1, run.count - 1), by: pointsInGroup) {
                    smallest.append(group(of: run, r, first...min(first + pointsInGroup, run.count - 1)))
                }
            }
            var groups: [LineGroup] = []
            groups.reserveCapacity(2 * smallest.count)
            func gather(_ range: Range<Int>) {
                let at = groups.count
                guard range.count > 1 else {
                    groups.append(smallest[range.lowerBound])
                    return
                }
                groups.append(LineGroup())
                let middle = (range.lowerBound + range.upperBound) / 2
                gather(range.lowerBound..<middle)
                let second = groups.count
                gather(middle..<range.upperBound)
                let (a, b) = (groups[at + 1], groups[second])
                groups[at] = LineGroup(
                    minX: min(a.minX, b.minX), maxX: max(a.maxX, b.maxX), minY: min(a.minY, b.minY),
                    maxY: max(a.maxY, b.maxY), second: second)
            }
            if !smallest.isEmpty { gather(smallest.indices) }
            return groups
        }

        private static func group(of run: [CGPoint], _ r: Int, _ points: ClosedRange<Int>) -> LineGroup {
            var group = LineGroup(run: r, first: points.lowerBound, last: points.upperBound)
            for index in points {
                let (x, y) = (Double(run[index].x), Double(run[index].y))
                guard abs(x) <= LineSearch.limit, abs(y) <= LineSearch.limit else {
                    // A point with no place on the map, or off it beyond counting: near everything.
                    (group.minX, group.maxX) = (-.infinity, .infinity)
                    (group.minY, group.maxY) = (-.infinity, .infinity)
                    return group
                }
                if x < group.minX { group.minX = x }
                if x > group.maxX { group.maxX = x }
                if y < group.minY { group.minY = y }
                if y > group.maxY { group.maxY = y }
            }
            return group
        }

        /// The smallest groups within reach, the nearer of each two first, so that the reach is
        /// shortened early: along the line, a stretch coming towards the box is nearer at every
        /// point than the last. `visit` may shorten the reach, and says whether to go on.
        private func search(_ search: inout LineSearch, _ visit: (LineGroup, inout LineSearch) -> Bool) {
            guard !groups.isEmpty else { return }
            _ = self.search(0, distanceSquared(to: 0, search), &search, visit)
        }

        private func search(
            _ at: Int, _ distance: Double, _ search: inout LineSearch, _ visit: (LineGroup, inout LineSearch) -> Bool
        ) -> Bool {
            if distance > search.farthest { return true }
            let second = groups[at].second
            guard second > 0 else { return visit(groups[at], &search) }
            let toFirst = distanceSquared(to: at + 1, search)
            let toSecond = distanceSquared(to: second, search)
            if toSecond < toFirst {
                return self.search(second, toSecond, &search, visit) && self.search(at + 1, toFirst, &search, visit)
            }
            return self.search(at + 1, toFirst, &search, visit) && self.search(second, toSecond, &search, visit)
        }

        private func distanceSquared(to index: Int, _ search: LineSearch) -> Double {
            work.measured += 1
            let group = groups[index]
            return search.distanceSquared(minX: group.minX, maxX: group.maxX, minY: group.minY, maxY: group.maxY)
        }

        // MARK: What a placement asks

        /// Every segment that comes within `reach` of `box`, and some that do not, in no
        /// set order. `visit` returns how near the ones after have to come, or `nil` to stop.
        func segments(near box: CGRect, within reach: Double, _ visit: (LineSegment) -> Double?) {
            var around = LineSearch(around: box, within: reach)
            search(&around) { group, around in
                let run = runs[group.run]
                guard group.first < group.last else { return true }
                for index in (group.first + 1)...group.last {
                    let (a, b) = (run[index - 1], run[index])
                    work.measured += 1
                    let least = around.distanceSquared(
                        minX: a.x < b.x ? a.x : b.x, maxX: a.x < b.x ? b.x : a.x, minY: a.y < b.y ? a.y : b.y,
                        maxY: a.y < b.y ? b.y : a.y)
                    if group.isPlaced, least > around.farthest { continue }
                    guard let reach = visit(LineSegment(run: group.run, index: index, a: a, b: b)) else { return false }
                    around.look(within: reach)
                }
                return true
            }
        }

        /// Whether `box` keeps at least `clearance` from the segments that `count`.
        func clears(_ box: CGRect, by clearance: Double, where count: (LineSegment) -> Bool) -> Bool {
            var clear = true
            segments(near: box, within: clearance) { segment in
                // Asked as "nearer than", which a stretch with no place on the map never is.
                clear = !(distance(from: segment, to: box) < clearance && count(segment))
                return clear ? clearance : nil
            }
            return clear
        }

        /// The point of the line nearest `place`, the first of them when several are; `nil` when
        /// none is at any distance.
        func nearestPoint(to place: CGPoint) -> LinePoint? {
            var nearest: LinePoint?
            points(near: place, within: .infinity) { run, index, distance in
                guard let best = nearest else {
                    if distance < .infinity { nearest = LinePoint(run: run, index: index, distance: distance) }
                    return distance < .infinity ? distance : .infinity
                }
                if distance < best.distance || (distance == best.distance && (run, index) < (best.run, best.index)) {
                    nearest = LinePoint(run: run, index: index, distance: distance)
                    return distance
                }
                return best.distance
            }
            return nearest
        }

        /// For each run, how far along it are the points within `reach` of `apex`, in order.
        func passes(of apex: CGPoint, within reach: Double) -> [[Double]] {
            var passes: [[Int]] = Array(repeating: [], count: runs.count)
            points(near: apex, within: reach) { run, index, distance in
                if distance <= reach { passes[run].append(index) }
                return reach
            }
            return passes.enumerated().map { run, indices in indices.sorted().map { travelled[run][$0] } }
        }

        /// Every point within `reach` of `place`, and some that are not, in no set order.
        /// `visit` returns how near the ones after have to be.
        private func points(near place: CGPoint, within reach: Double, _ visit: (Int, Int, Double) -> Double) {
            var around = LineSearch(around: CGRect(origin: place, size: .zero), within: reach)
            search(&around) { group, around in
                let run = runs[group.run]
                // The last point of a group is the first of the next, but for the last of the run.
                let end = group.last == run.count - 1 ? group.last : group.last - 1
                for index in group.first...end {
                    work.measured += 1
                    around.look(
                        within: visit(group.run, index, hypot(run[index].x - place.x, run[index].y - place.y)))
                }
                return true
            }
        }

        /// The distance from `segment` to `box`; 0 when it crosses it.
        func distance(from segment: LineSegment, to box: CGRect) -> Double {
            work.measured += 1
            return CornerLabelPlacement.distance(from: segment.a, to: segment.b, box: box)
        }
    }
}

/// A count of the points, segments and groups measured.
final class LineWork {
    var measured = 0
}

/// The stretch between point `index - 1` of run `run` and the next.
struct LineSegment {
    let run: Int
    let index: Int
    let a: CGPoint
    let b: CGPoint
}

/// A point of the line, and how far it is from a place.
struct LinePoint {
    let run: Int
    let index: Int
    let distance: Double
}

/// Neighbouring points of the line, or two groups of them, and the rectangle they fill.
private struct LineGroup {
    var minX = Double.infinity
    var maxX = -Double.infinity
    var minY = Double.infinity
    var maxY = -Double.infinity
    /// For a group of two groups, the second; the first is the one after this.
    var second = 0
    /// For one of the smallest, the run its points are of.
    var run = 0
    /// Its points, the last of them the first of the group after.
    var first = 0
    var last = 0

    /// Whether every point of it has a place that can be reckoned with.
    var isPlaced: Bool { minX > -.infinity }
}

/// Looks for what comes within a reach of a box, passing over what is farther.
private struct LineSearch {
    /// More than rounding can put a measured distance out by, up to `limit` from the origin.
    static let slop = 0.001
    /// Beyond this, or with no number for a place, nothing is passed over.
    static let limit = 1e6

    let left: Double
    let right: Double
    let bottom: Double
    let top: Double
    let bounded: Bool
    /// The square of the reach, and a little.
    var farthest = Double.infinity

    init(around box: CGRect, within reach: Double) {
        (left, right, bottom, top) = (box.minX, box.maxX, box.minY, box.maxY)
        bounded =
            abs(left) <= LineSearch.limit && abs(right) <= LineSearch.limit && abs(bottom) <= LineSearch.limit
            && abs(top) <= LineSearch.limit
        look(within: reach)
    }

    mutating func look(within reach: Double) {
        farthest = bounded ? (reach + Self.slop) * (reach + Self.slop) : .infinity
    }

    /// The square of how far off what lies between these edges is, at the least.
    func distanceSquared(minX: Double, maxX: Double, minY: Double, maxY: Double) -> Double {
        let dx = minX > right ? minX - right : (left > maxX ? left - maxX : 0)
        let dy = minY > top ? minY - top : (bottom > maxY ? bottom - maxY : 0)
        return dx * dx + dy * dy
    }
}
