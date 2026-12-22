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
    /// the estimate beyond them, and out to what the laps together drove.
    static func road(
        _ estimate: [Span], movedTo edges: TrackEdges, line: Line, driven: [Span?], options: Options
    ) -> [Span] {
        func moved(_ points: [GeoPoint], _ side: KeyPath<Span, Double>) -> [Double] {
            let limit = max(options.maximumRealSideWidth, options.minimumSideWidth)
            let found = EdgeLoop(points, on: line.plane).offsets(from: line, reach: options.edgeReachMeters)
            return blended(
                found.map { $0.map { min(max($0, -limit), limit) } }, into: estimate.map { $0[keyPath: side] },
                over: options.widthSmoothingMeters / line.step)
        }
        let (lefts, rights) = (moved(edges.left, \.left), moved(edges.right, \.right))
        return estimate.indices.map { index in
            // The line may be a little outside a real edge, by the GPS or with a wheel on the kerb.
            let left = min(lefts[index], driven[index]?.left ?? 0, -options.minimumSideWidth)
            let right = max(rights[index], driven[index]?.right ?? 0, options.minimumSideWidth)
            return Span(left: left, right: right)
        }
    }

    /// The strip laps drove together at each distance, half a car added either side; `nil` where no
    /// two were near each other. Unlike `corridor`, neither the line nor one other lap by itself is
    /// evidence of road: a real edge knows better than either.
    static func drivenTogether(_ offsets: [[Double]], options: Options) -> [Span?] {
        offsets.map { offsets in
            guard let near = supported(offsets, within: options.lapSupportMeters) else { return nil }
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
        // Steps by the cell their middle is in. Cells are as wide as a step's middle can be away.
        let size = reach + TrackEdges.longestStep / 2
        func cell(_ point: SIMD2<Double>) -> SIMD2<Int> {
            SIMD2(Int((point.x / size).rounded(.down)), Int((point.y / size).rounded(.down)))
        }
        var cells: [SIMD2<Int>: [Int]] = [:]
        for index in points.indices where gaps[index + 1] == gaps[index] {
            cells[cell((points[index] + points[(index + 1) % points.count]) / 2), default: []].append(index)
        }
        return zip(line.points, line.headings).map { point, degrees in
            let heading = degrees * .pi / 180
            let (forward, right) = (SIMD2(sin(heading), cos(heading)), SIMD2(cos(heading), -sin(heading)))
            let home = cell(point)
            var found: [Crossing] = []
            for dx in -1...1 {
                for dy in -1...1 {
                    for index in cells[SIMD2(home.x + dx, home.y + dy)] ?? [] {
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
                }
            }
            return Array(found.sorted { abs($0.right) < abs($1.right) }.prefix(Self.crossingsKept))
        }
    }
}
