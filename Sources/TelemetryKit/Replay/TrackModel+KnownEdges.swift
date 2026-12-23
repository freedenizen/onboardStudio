import Foundation

// The road at a circuit's real edges, where its definition has them (#918). They are places in the
// world, so each side's width at a sample is how far along the perpendicular its edge is.
extension TrackModel {
    /// The line the road is built along: a point every `step` metres, with the way it goes there.
    struct Line {
        var points: [SIMD2<Double>]
        /// Degrees clockwise from north.
        var headings: [Double]
        var plane: Plane
        var step: Double
    }

    /// `estimate` with its edges moved to the real ones wherever those are known, blended back into
    /// the estimate beyond them, and out to what the laps together drove; and where each real edge itself is.
    static func road(
        _ estimate: [Span], movedTo edges: TrackEdges, line: Line, driven: [Span?], options: Options
    ) -> ([Span], [RealEdges.Pair]) {
        func moved(_ points: [GeoPoint], _ side: KeyPath<Span, Double>, isRight: Bool)
            -> (offsets: [Double], real: [RealEdge?])
        {
            let estimate = estimate.map { $0[keyPath: side] }
            let edge = EdgeLoop(points, on: line.plane)
            guard edge.isEdge(of: line, onTheRight: isRight, options: options) else {
                return (estimate, estimate.map { _ in nil })
            }
            let limit = max(options.maximumRealSideWidth, options.minimumSideWidth)
            let offsets = edge.offsets(from: line, reach: options.edgeReachMeters)
            let doubted = RealEdges.Doubted(edges, isRight ? .right : .left, on: line.plane)
            let real = offsets.indices.map { index -> RealEdge? in
                guard let offset = offsets[index], abs(offset) <= limit else { return nil }
                let heading = line.headings[index] * .pi / 180
                let place = line.points[index] + SIMD2(cos(heading), -sin(heading)) * offset
                return RealEdge(metres: isRight ? offset : -offset, isUncertain: doubted.contains(place))
            }
            let held = blended(
                offsets.map { $0.map { min(max($0, -limit), limit) } }, into: estimate,
                over: options.widthSmoothingMeters / line.step)
            return (held, real)
        }
        let (lefts, rights) = (moved(edges.left, \.left, isRight: false), moved(edges.right, \.right, isRight: true))
        let spans = estimate.indices.map { index in
            // The line may be a little outside a real edge, by the GPS or with a wheel on the kerb.
            let left = min(lefts.offsets[index], driven[index]?.left ?? 0, -options.minimumSideWidth)
            let right = max(rights.offsets[index], driven[index]?.right ?? 0, options.minimumSideWidth)
            return Span(left: left, right: right)
        }
        return (spans, zip(lefts.real, rights.real).map { .init(left: $0, right: $1) })
    }

    /// The strip laps drove together at each distance, half a car added either side; `nil` where no
    /// two were near each other, or not `agreeing` of them, as a share, where that is more. Unlike `corridor`, neither the line nor one other lap by itself is
    /// evidence of road: a real edge knows better than either.
    static func drivenTogether(_ offsets: [[Double]], agreeing: Double = 0, options: Options) -> [Span?] {
        offsets.map { offsets in
            // One for each lap that was laid on the line, and none for another.
            let laps = max(Int((agreeing * Double(offsets.count)).rounded(.up)), 2)
            guard let near = supported(offsets, within: options.lapSupportMeters, by: laps) else { return nil }
            return Span(left: near.low - options.edgeMargin, right: near.high + options.edgeMargin)
        }
    }

    /// `known` where there is a value, and elsewhere `estimate` moved by as much as the known values
    /// either side are off it, less and less over `reach` samples, so that there is no step where one
    /// takes over from the other.
    static func blended(_ known: [Double?], into estimate: [Double], over reach: Double) -> [Double] {
        let count = estimate.count
        guard let first = known.firstIndex(where: { $0 != nil }) else { return estimate }
        // How many samples back the last known one is, and how many on the next, round the loop.
        var back = [Int](repeating: 0, count: count)
        var on = back
        for turn in 1..<max(count, 1) {
            let index = (first + turn) % count
            if known[index] == nil { back[index] = back[(index + count - 1) % count] + 1 }
            let mirrored = (first + count - turn) % count
            if known[mirrored] == nil { on[mirrored] = on[(mirrored + 1) % count] + 1 }
        }
        func correction(at index: Int) -> Double { (known[index] ?? estimate[index]) - estimate[index] }
        return estimate.indices.map { index in
            if let value = known[index] { return value }
            let (x, y) = (Double(back[index]), Double(on[index]))
            let ofLast = max(0, 1 - x / reach) * y / (x + y)
            let ofNext = max(0, 1 - y / reach) * x / (x + y)
            return estimate[index] + ofLast * correction(at: (index + count - back[index]) % count)
                + ofNext * correction(at: (index + on[index]) % count)
        }
    }
}

extension TrackModel.RealEdge {
    /// Between two samples: known only where it is at both.
    static func between(_ a: Self?, _ b: Self?, _ fraction: Double) -> Self? {
        guard fraction > 0 else { return a }
        guard let a, let b else { return nil }
        return Self(metres: a.metres + (b.metres - a.metres) * fraction, isUncertain: a.isUncertain || b.isUncertain)
    }
}

/// A circuit's real edges along a line.
enum RealEdges {
    /// The two at one place.
    struct Pair {
        var left: TrackModel.RealEdge?
        var right: TrackModel.RealEdge?
    }

    /// The stretches of one side the measuring was not sure of.
    struct Doubted {
        private let stretches: [TrackEdges.Stretch]
        private let points: [SIMD2<Double>]

        init(_ edges: TrackEdges, _ side: TrackEdges.Side, on plane: TrackModel.Plane) {
            stretches = edges.uncertain.filter { $0.side == side }
            points =
                stretches.isEmpty
                ? []
                : (side == .left ? edges.left : edges.right).map {
                    plane.point(latitude: $0.latitude, longitude: $0.longitude)
                }
        }

        /// Whether the point of the edge nearest `place` is in one of them, which may run across the join.
        func contains(_ place: SIMD2<Double>) -> Bool {
            var nearest = (index: 0, squared: Double.infinity)
            for (index, point) in points.enumerated() {
                let away = point - place
                let squared = (away * away).sum()
                if squared < nearest.squared { nearest = (index, squared) }
            }
            return stretches.contains { stretch in
                stretch.first <= stretch.last
                    ? (stretch.first...stretch.last).contains(nearest.index)
                    : nearest.index >= stretch.first || nearest.index <= stretch.last
            }
        }
    }
}

/// One side's edge on the plane, walked in step with a lap.
struct EdgeLoop {
    /// Where the perpendicular at a sample of the line meets the edge.
    private struct Crossing {
        /// Metres right of the line.
        var right: Double
        /// Metres round the loop from its first point.
        var along: Double
        /// Gaps in the loop before it.
        var gapsBefore: Int
    }

    private let points: [SIMD2<Double>]
    /// Metres round the loop to each point, and to the first again.
    private let along: [Double]
    /// Gaps before the step from each point, and in the whole loop.
    private let gaps: [Int]
    private var length: Double { along[along.count - 1] }

    /// The most crossings looked at for a sample, the nearest: a sound edge has one or two.
    private static let crossingsKept = 8
    /// How many places round the lap a walk is begun from.
    private static let walks = 24

    init(_ places: [GeoPoint], on plane: TrackModel.Plane) {
        points = places.map { plane.point(latitude: $0.latitude, longitude: $0.longitude) }
        var along = [0.0]
        var gaps = [0]
        for index in points.indices {
            let step = points[(index + 1) % points.count] - points[index]
            let metres = (step.x * step.x + step.y * step.y).squareRoot()
            along.append(along[index] + metres)
            gaps.append(gaps[index] + (metres > TrackEdges.longestStep ? 1 : 0))
        }
        self.along = along
        self.gaps = gaps
    }

    /// Whether the edge runs the way `line` does and lies on the side it is said to: a file may list
    /// it against the lap, or have left and right the wrong way round. Such an edge is of no use, and
    /// has to be told as a whole. Piece by piece it can pass for one, since where the circuit runs back
    /// beside itself the next leg's edge listed the wrong way runs with this leg.
    ///
    /// Each step of the edge has a say by its length, when the nearest piece of line going its way and
    /// the nearest going against it are further apart than a road is wide. Between two legs they are
    /// not, and the step may be either's. An edge with no step to tell it by is taken at its word, so
    /// one known on a part of the lap is used, wherever that part is.
    func isEdge(of line: TrackModel.Line, onTheRight: Bool, options: TrackModel.Options) -> Bool {
        let reach = options.edgeReachMeters
        let samples = Cells(line.points, size: reach)
        var (withLap, toTheRight) = (0.0, 0.0)
        for index in points.indices where !isGap(from: index) {
            let step = points[(index + 1) % points.count] - points[index]
            let middle = points[index] + step / 2
            let length = along[index + 1] - along[index]
            var (going, against, offset) = (reach, reach, 0.0)
            for sample in samples.near(middle) {
                let away = middle - line.points[sample]
                let distance = (away * away).sum().squareRoot()
                let (forward, right) = Self.directions(line.headings[sample])
                if (step * forward).sum() > 0 {
                    if distance < going { (going, offset) = (distance, (away * right).sum()) }
                } else {
                    against = min(against, distance)
                }
            }
            if abs(against - going) > options.defaultWidth { withLap += against > going ? length : -length }
            toTheRight += offset * length
        }
        return withLap >= 0 && (onTheRight ? toTheRight > 0 : toTheRight < 0)
    }

    /// Metres right of each sample of the line the edge is, `nil` where it is not known or further
    /// than `reach`.
    ///
    /// A circuit runs back beside itself, so the nearest edge need not be this piece of road's. Edge
    /// and lap are in the same order, so the edge is walked with the lap: as far on as the lap has
    /// come, give or take `reach` for the way round the outside of a bend. Where a walk begins decides
    /// which piece of edge it follows, so several are made, and the one that stays with the lap
    /// longest and nearest is the road's.
    func offsets(from line: TrackModel.Line, reach: Double) -> [Double?] {
        let crossings = crossings(of: line, reach: reach)
        let met = crossings.indices.filter { !crossings[$0].isEmpty }
        var best = (score: 0.0, offsets: [Double?](repeating: nil, count: crossings.count))
        for place in 0..<min(Self.walks, met.count) {
            let seed = met[place * met.count / min(Self.walks, met.count)]
            for start in crossings[seed] {
                let offsets = walk(crossings, from: seed, start, step: line.step, slack: reach)
                let score = offsets.reduce(0) { $0 + ($1.map { 1 - abs($0) / (2 * reach) } ?? 0) }
                if score > best.score { best = (score, offsets) }
            }
        }
        return best.offsets
    }

    private func walk(_ crossings: [[Crossing]], from seed: Int, _ start: Crossing, step: Double, slack: Double)
        -> [Double?]
    {
        var offsets = [Double?](repeating: nil, count: crossings.count)
        offsets[seed] = start.right
        var last = (turn: 0, crossing: start)
        // One lap goes round the edge once: a second time is another piece of road beside it.
        var walked = 0.0
        for turn in 1..<max(crossings.count, 1) {
            let index = (seed + turn) % crossings.count
            let travelled = Double(turn - last.turn) * step
            var next: (crossing: Crossing, advance: Double)?
            for crossing in crossings[index] {
                guard let advance = advance(from: last.crossing, to: crossing, travelled: travelled, slack: slack),
                    walked + advance < length,
                    abs(advance - travelled) < next.map({ abs($0.advance - travelled) }) ?? .infinity
                else { continue }
                next = (crossing, advance)
            }
            guard let next else { continue }
            offsets[index] = next.crossing.right
            walked += next.advance
            last = (turn, next.crossing)
        }
        return offsets
    }

    /// Metres round the edge from one crossing to the next, or `nil` when that is not in step with
    /// `travelled` metres of the lap. A little back is possible: an edge inside a bend can wobble.
    private func advance(from: Crossing, to: Crossing, travelled: Double, slack: Double) -> Double? {
        let ahead = to.along >= from.along ? to.along - from.along : to.along - from.along + length
        for advance in [ahead, ahead - length] where abs(advance - travelled) <= slack { return advance }
        // A gap is measured straight across and the lap went round, so it may be any amount less.
        let gapsBetween = to.gapsBefore - from.gapsBefore + (to.along >= from.along ? 0 : gaps[points.count])
        return gapsBetween > 0 && ahead < travelled ? ahead : nil
    }

    /// Where the perpendicular at each sample meets the edge within `reach`, going the lap's way:
    /// the road beside this one, driven the other way, is none of its edges.
    private func crossings(of line: TrackModel.Line, reach: Double) -> [[Crossing]] {
        // A step's middle can be half the longest step further than where the perpendicular meets it.
        let middles = points.indices.map { (points[$0] + points[($0 + 1) % points.count]) / 2 }
        let steps = Cells(middles, size: reach + TrackEdges.longestStep / 2)
        return zip(line.points, line.headings).map { point, heading in
            let (forward, right) = Self.directions(heading)
            var found: [Crossing] = []
            for index in steps.near(point) where !isGap(from: index) {
                let (a, b) = (points[index] - point, points[(index + 1) % points.count] - point)
                let (behind, ahead) = ((a * forward).sum(), (b * forward).sum())
                guard behind <= 0, ahead > 0 else { continue }
                let part = -behind / (ahead - behind)
                let offset = (a * right).sum() + part * ((b - a) * right).sum()
                guard abs(offset) <= reach else { continue }
                found.append(
                    Crossing(
                        right: offset, along: along[index] + part * (along[index + 1] - along[index]),
                        gapsBefore: gaps[index]))
            }
            return Array(found.sorted { abs($0.right) < abs($1.right) }.prefix(Self.crossingsKept))
        }
    }

    /// Whether the edge is not known between a point and the next.
    private func isGap(from index: Int) -> Bool { gaps[index + 1] > gaps[index] }

    /// A metre ahead and a metre to the right, going `heading` degrees clockwise from north.
    private static func directions(_ heading: Double) -> (forward: SIMD2<Double>, right: SIMD2<Double>) {
        let radians = heading * .pi / 180
        return (SIMD2(sin(radians), cos(radians)), SIMD2(cos(radians), -sin(radians)))
    }

    /// Points by the square of ground they are in.
    private struct Cells {
        private let size: Double
        private var indices: [SIMD2<Int>: [Int]] = [:]

        init(_ points: [SIMD2<Double>], size: Double) {
            self.size = max(size, 1)
            for (index, point) in points.enumerated() { indices[cell(of: point), default: []].append(index) }
        }

        private func cell(of point: SIMD2<Double>) -> SIMD2<Int> {
            SIMD2(Int((point.x / size).rounded(.down)), Int((point.y / size).rounded(.down)))
        }

        /// Every point within `size` of `point`, and some further off.
        func near(_ point: SIMD2<Double>) -> [Int] {
            let home = cell(of: point)
            return (-1...1).flatMap { dx in
                (-1...1).flatMap { dy in indices[SIMD2(home.x + dx, home.y + dy)] ?? [] }
            }
        }
    }
}
