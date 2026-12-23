import Foundation

// Where the road lies about the line driven on it (#917). A racing line uses the whole road in the
// course of a corner and none of it in particular on a straight, so the laps alone cannot say how
// wide the road is at a place: they say where it must be, the corners say which edge the line is
// near, and a circuit's usual width says the rest.
extension TrackModel {
    /// A strip across the road in metres right of the line: `left` is where it begins and is
    /// negative left of the line, `right` where it ends.
    struct Span: Equatable {
        var left: Double
        var right: Double

        var width: Double { right - left }

        /// This strip moved the least distance that puts `other` inside it, its width kept; `other`
        /// itself where that is the wider.
        func covering(_ other: Span) -> Span {
            guard other.width < width else { return other }
            let shift = max(0, other.right - right) + min(0, other.left - left)
            return Span(left: left + shift, right: right + shift)
        }
    }

    /// The road at each distance, but for what a bend's radius allows (`limited`).
    static func edges(
        of reference: LapProfile, offsets: [[Double]], corners: [Corner], at distances: [Double], options: Options
    ) -> [Span] {
        let step = distances.count > 1 ? distances[1] - distances[0] : options.stepMeters
        let corridor = corridor(offsets: offsets, options: options)
        let width = circuitWidth(corridor: corridor, options: options)
        let positions = linePositions(for: corners, at: distances, lap: reference.lengthMeters, options: options)
        let road = zip(positions, corridor).map { position, driven in
            Span(left: -position * width, right: (1 - position) * width).covering(driven)
        }
        let window = Int((options.widthSmoothingMeters / step).rounded())
        let lefts = circularMovingAverage(road.map(\.left), window: window)
        let rights = circularMovingAverage(road.map(\.right), window: window)
        // Smoothing cuts across the peaks, which can leave what was driven outside the road again.
        return corridor.indices.map { Span(left: lefts[$0], right: rights[$0]).covering(corridor[$0]) }
    }

    /// The strip the laps drove at each distance, half a car added either side: out to the furthest
    /// lap that another came near, so that one by itself off the road does not make road of it. The
    /// line itself is always in it; with no lap to measure it is the line alone.
    static func corridor(offsets: [[Double]], options: Options) -> [Span] {
        offsets.map { offsets in
            var (low, high) = (offsets.first, offsets.last)
            if offsets.count >= options.lapsNeedingSupport {
                let near = supported(offsets, within: options.lapSupportMeters)
                (low, high) = (near?.low, near?.high)
            }
            return Span(left: min(low ?? 0, 0) - options.edgeMargin, right: max(high ?? 0, 0) + options.edgeMargin)
        }
    }

    /// How far right of the line each lap ran at each distance, metres, in order.
    static func offsets(of laps: [LapProfile], from reference: LapProfile, at distances: [Double], options: Options)
        -> [[Double]]
    {
        let matches = laps.compactMap {
            PositionMatcher.match(lap: $0, reference: reference, tolerance: options.matchToleranceMeters)?.lateral
        }
        return distances.map { distance in
            let gridIndex = Int((distance / reference.stepMeters).rounded())
            return matches.map { $0[min(gridIndex, $0.count - 1)] }.sorted()
        }
    }

    /// The furthest of `sorted` either way that another is within `metres` of, or as many others as make `laps` of
    /// them; `nil` when none is.
    static func supported(_ sorted: [Double], within metres: Double, by laps: Int = 2) -> (low: Double, high: Double)? {
        // In order, the nearest to one are next to it.
        let near = zip(sorted, sorted.dropFirst(max(laps, 2) - 1)).filter { $1 - $0 <= metres }
        return near.first.flatMap { first in near.last.map { (first.0, $0.1) } }
    }

    /// One width for the whole lap, as circuits state it: the usual one, or more where the laps
    /// spread wider than that round enough of the lap.
    static func circuitWidth(corridor: [Span], options: Options) -> Double {
        let driven = quantile(options.circuitWidthQuantile, of: corridor.map(\.width).sorted()) ?? 0
        return min(max(options.defaultWidth, driven), max(options.defaultWidth, options.maximumWidth))
    }

    /// How far across the road the line is at each distance, 0 at the left edge and 1 at the right:
    /// by the outside edge where a corner begins and ends, by the inside edge at its apex, and moving
    /// evenly between those places, along the straights too. In the middle with no corners.
    ///
    /// The inside edge of a corner is the outside edge of a corner the other way, so with one coming a
    /// line has no reason to leave it: it holds that side until it turns in. The further off the next
    /// corner is, the more of the road the exit runs out over.
    static func linePositions(for corners: [Corner], at distances: [Double], lap: Double, options: Options)
        -> [Double]
    {
        // Distances run on past the finish line rather than starting again, so that a corner on the
        // line, and the straight across it, are stretches like any other.
        var anchors: [(distance: Double, position: Double)] = []
        func add(_ distance: Double, _ fromOutside: Double, turnsRight: Bool) {
            let ordered = max(distance, anchors.last?.distance ?? -.infinity)
            anchors.append((ordered, turnsRight ? fromOutside : 1 - fromOutside))
        }
        func ahead(from: Double, to: Double) -> Double { to >= from ? to - from : to - from + lap }
        for (index, corner) in corners.enumerated() {
            let apex = corner.apexDistance
            let right = corner.turnsRight
            // The first corner comes after the last, across the finish line.
            let next = corners[(index + 1) % corners.count]
            let link = ahead(from: corner.endDistance, to: next.startDistance)
            let runOut = next.turnsRight == right ? 1 : min(link / max(options.linkedCornerFarMeters, 1), 1)
            let exit = options.cornerApexPosition + (options.cornerEntryPosition - options.cornerApexPosition) * runOut
            add(apex - ahead(from: corner.startDistance, to: apex), options.cornerEntryPosition, turnsRight: right)
            add(apex, options.cornerApexPosition, turnsRight: right)
            add(apex + ahead(from: apex, to: corner.endDistance), exit, turnsRight: right)
        }
        guard let first = anchors.first, lap > 0 else { return [Double](repeating: 0.5, count: distances.count) }
        anchors.append((max(first.distance + lap, anchors[anchors.count - 1].distance), first.position))
        return distances.map { distance in
            let into = (distance - first.distance).truncatingRemainder(dividingBy: lap)
            let at = first.distance + (into < 0 ? into + lap : into)
            guard let next = anchors.firstIndex(where: { $0.distance > at }), next > 0 else { return first.position }
            let (from, to) = (anchors[next - 1], anchors[next])
            return from.position
                + (to.position - from.position) * (at - from.distance) / (to.distance - from.distance)
        }
    }

    /// The road with its inside edge held to what each bend allows. The outside of a bend has all
    /// the room it wants, so only the inside is held in.
    static func limited(_ road: [Span], toTheInsideOf headings: [Double], step: Double, options: Options) -> [Span] {
        let count = road.count
        /// Degrees turned from each sample to the next, positive to the right.
        let turns = (0..<count).map {
            CornerDetector.signedDifference(headings[($0 + 1) % count], headings[$0])
        }
        func reach(_ degrees: Double) -> Double {
            guard degrees > 0.01 else { return .infinity }
            return max(options.minimumSideWidth, step / (degrees * .pi / 180) * options.insideRadiusFraction)
        }
        return road.indices.map { index in
            // The ribbon's quads either side of a sample both have an edge there.
            let (before, after) = (turns[(index + count - 1) % count], turns[index])
            return Span(
                left: max(road[index].left, -reach(max(-before, -after))),
                right: min(road[index].right, reach(max(before, after))))
        }
    }

    /// The value a `fraction` of the way through `sorted`, interpolated; `nil` of nothing.
    static func quantile(_ fraction: Double, of sorted: [Double]) -> Double? {
        guard let last = sorted.indices.last else { return nil }
        let place = min(max(fraction, 0), 1) * Double(last)
        let lower = Int(place)
        let upper = min(lower + 1, last)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (place - Double(lower))
    }
}
