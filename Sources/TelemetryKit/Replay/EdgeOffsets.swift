import Foundation

/// A circuit's two edges as metres to either side of a lap's line (#918): what measuring them makes and
/// what adjusting them by hand changes. `TrackEdges` keeps them as places in the world.
public struct EdgeOffsets: Sendable, Equatable {
    /// How well a piece of edge is known.
    public enum Standing: Sendable, Equatable {
        case known
        /// Measured without being sure of it.
        case uncertain
        /// Not measured: the road's estimate, and not kept as an edge.
        case estimated
    }

    public struct Place: Sendable, Equatable {
        /// Metres from the line towards the side the edge is on; negative beyond the line.
        public var offset: Double
        public var standing: Standing

        public init(offset: Double, standing: Standing) {
            self.offset = offset
            self.standing = standing
        }
    }

    public let line: EdgeLine
    /// One for each station of the line.
    public var left: [Place]
    public var right: [Place]

    public init(line: EdgeLine, left: [Place], right: [Place]) {
        self.line = line
        self.left = left
        self.right = right
    }

    public subscript(side: TrackEdges.Side) -> [Place] {
        get { side == .left ? left : right }
        set { if side == .left { left = newValue } else { right = newValue } }
    }

    /// The edges `known` along a session's best lap, and the road's estimate where they are not, or
    /// everywhere when there are none. `nil` for a lap with no position.
    public static func read(
        _ known: TrackEdges?, reference: LapProfile, laps: [LapProfile],
        options: TrackModel.Options = TrackModel.Options()
    ) -> EdgeOffsets? {
        guard let line = EdgeLine(reference: reference, laps: laps, options: options),
            let road = TrackModel.make(reference: reference, laps: laps, options: options),
            road.samples.count == line.count
        else { return nil }
        func side(_ side: TrackEdges.Side, estimate: [Double]) -> [Place] {
            guard let known else { return estimate.map { Place(offset: $0, standing: .estimated) } }
            return Self.places(of: known, side, on: line, estimate: estimate, options: options)
        }
        return EdgeOffsets(
            line: line, left: side(.left, estimate: road.samples.map(\.leftWidth)),
            right: side(.right, estimate: road.samples.map(\.rightWidth)))
    }

    private static func places(
        of known: TrackEdges, _ side: TrackEdges.Side, on line: EdgeLine, estimate: [Double],
        options: TrackModel.Options
    ) -> [Place] {
        let places = side == .left ? known.left : known.right
        let edge = EdgeLoop(places, on: line.plane)
        let road = TrackModel.Line(
            points: line.points, headings: line.rights.map { atan2(-$0.y, $0.x) * 180 / .pi }, plane: line.plane,
            step: line.step)
        guard edge.isEdge(of: road, onTheRight: side == .right, options: options) else {
            return estimate.map { Place(offset: $0, standing: .estimated) }
        }
        let offsets = edge.offsets(from: road, reach: options.edgeReachMeters).map { offset in
            offset.map { side == .right ? $0 : -$0 }
        }
        let blended = TrackModel.blended(offsets, into: estimate, over: options.widthSmoothingMeters / line.step)
        let unsure = known.uncertain.filter { $0.side == side }.map { stretch in
            (stretch, places.map { line.plane.point(latitude: $0.latitude, longitude: $0.longitude) })
        }
        return offsets.indices.map { index in
            guard let offset = offsets[index] else { return Place(offset: blended[index], standing: .estimated) }
            let place = line.point(side, offset, at: index)
            let isUnsure = unsure.contains { stretch, points in Self.isNearest(to: place, in: stretch, of: points) }
            return Place(offset: offset, standing: isUnsure ? .uncertain : .known)
        }
    }

    /// Whether the point of the edge nearest `place` is one of `stretch`, which may run across the join.
    private static func isNearest(
        to place: SIMD2<Double>, in stretch: TrackEdges.Stretch, of points: [SIMD2<Double>]
    ) -> Bool {
        var nearest = (index: 0, squared: Double.infinity)
        for (index, point) in points.enumerated() {
            let away = point - place
            let squared = (away * away).sum()
            if squared < nearest.squared { nearest = (index, squared) }
        }
        return stretch.first <= stretch.last
            ? (stretch.first...stretch.last).contains(nearest.index)
            : nearest.index >= stretch.first || nearest.index <= stretch.last
    }

    /// The edges as places, those that are only estimated left out: Replay makes its own estimate there.
    /// An estimated piece too short to be a gap in the file is kept as an uncertain one, since the edge
    /// is drawn straight across it either way. `nil` when neither side is known anywhere.
    public func edges(source: TrackEdges.Source, adjustedByHand: Bool = false, measured: Date = Date())
        -> TrackEdges?
    {
        var uncertain: [TrackEdges.Stretch] = []
        func points(_ side: TrackEdges.Side) -> [GeoPoint] {
            var places = self[side]
            for run in line.runs(where: { places[$0].standing == .estimated })
            where Double(run.count + 1) * line.step <= TrackEdges.longestStep {
                for turn in 0..<run.count { places[(run.first + turn) % line.count].standing = .uncertain }
            }
            let kept = places.indices.filter { places[$0].standing != .estimated }
            guard kept.count >= 2 else { return [] }
            let runs = line.runs { places[$0].standing == .uncertain }
            let order = Dictionary(uniqueKeysWithValues: kept.enumerated().map { ($1, $0) })
            for run in runs {
                guard let first = order[run.first], let last = order[(run.first + run.count - 1) % line.count] else {
                    continue
                }
                uncertain.append(.init(side: side, first: first, last: last))
            }
            return kept.map { line.place(side, places[$0].offset, at: $0) }
        }
        let (lefts, rights) = (points(.left), points(.right))
        return TrackEdges(
            left: lefts, right: rights, source: source, uncertain: uncertain, adjustedByHand: adjustedByHand,
            measured: measured
        ).sanitised()
    }
}
