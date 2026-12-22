import Foundation

/// What Coaching draws of one corner: the lap's line and the reference's through it, the session's other
/// laps, where each braked and was slowest, and the road between the circuit's real edges where it has
/// them (#918). Metres east and north of the reference's apex.
///
/// An edge is drawn where it is known to be, though Replay's road is wider where laps drove beyond it, so a line
/// can cross one. Where there is only Replay's estimate nothing is drawn: beside two lines drawn to be
/// compared it would read as tarmac somebody measured.
public struct CornerPicture: Sendable, Equatable {
    public enum MarkKind: Sendable { case brakePoint, slowest }

    public struct Mark: Sendable, Equatable {
        public var point: SIMD2<Double>
        public var kind: MarkKind
        public var isReference: Bool
    }

    /// A piece of one edge, in driving order.
    public struct Edge: Sendable, Equatable {
        public var side: TrackEdges.Side
        public var points: [SIMD2<Double>]
        /// Track Edges… still wants somebody to look at it.
        public var isUncertain: Bool
    }

    /// From the inside edge at the apex, from the outside one where the corner ends.
    public enum RoomPlace: Sendable { case apex, exit }

    /// How far the lap's line was from the edge that matters at a place.
    public struct Room: Sendable, Equatable {
        public var place: RoomPlace
        public var metres: Double
    }

    /// How far past the corner's own stretch the picture reaches either way.
    public static let marginMeters = 80.0
    /// How far a good GPS can put a lap from the true ground.
    public static let groundErrorMeters = 3.0
    /// How far off the road drawn for Replay a lap can be and still be said to be on it.
    static let besideTheRoadMeters = 5.0
    /// Metres along the lap from one point of a line to the next.
    static let stepMeters = 2.0
    /// How far along the road a place is looked for from where the lap's distance puts it.
    static let searchMeters = 100.0

    public private(set) var reference: [SIMD2<Double>] = []
    public private(set) var lap: [SIMD2<Double>] = []
    public private(set) var others: [[SIMD2<Double>]] = []
    public private(set) var marks: [Mark] = []
    public private(set) var edges: [Edge] = []
    /// The road, where both its edges are real: the left edge on, then the right one back.
    public private(set) var surface: [[SIMD2<Double>]] = []
    /// Whether an edge is drawn and is missing somewhere along the lines.
    public private(set) var isPartOfTheRoadUnknown = false
    /// Only what is beyond the GPS's error and from an edge that is sure; none when the session's GPS is coarser
    /// than a good one's.
    public private(set) var room: [Room] = []
    /// How far this session's GPS can put a lap from the true ground: `groundErrorMeters`, or what was measured
    /// of it where that is worse.
    public private(set) var lineErrorMeters = groundErrorMeters
    /// Whether there are edges here that are not drawn because the session's GPS is rated poor: how much road a
    /// lap left cannot be read off it, and its lines would lie in the grass.
    public private(set) var isRoadLeftOut = false

    public var hasRoad: Bool { !edges.isEmpty }
    /// Whether the session's own GPS is coarser than what is said of a good one.
    public var isCoarse: Bool { lineErrorMeters > Self.groundErrorMeters }
    public var isPartUncertain: Bool { edges.contains(where: \.isUncertain) }

    /// The corner of `comparison`, one of `analysis`'s. `others` are the session's other laps. `road` is the
    /// one built from the session the analysis's lap is of, with its circuit's edges; the lap's own distances
    /// say which piece of it the corner is on, so the reference may be from anywhere. `gps` is that session's.
    public init(
        analysis: CoachingAnalysis, comparison: CornerComparison, others: [LapProfile] = [], road: TrackModel? = nil,
        gps: GPSQuality? = nil
    ) {
        lineErrorMeters = max(Self.groundErrorMeters, gps?.precisionMeters ?? 0)
        let corner = comparison.reference.corner
        guard let apex = analysis.reference.position(atDistance: corner.apexDistance) else { return }
        let plane = TrackModel.Plane(latitude0: apex.latitude, longitude0: apex.longitude)
        // Beside the start/finish line it stops there, as the lap does.
        let from = max(0, min(comparison.reference.phaseStart, corner.startDistance) - Self.marginMeters)
        let to = min(analysis.reference.lengthMeters, corner.endDistance + Self.marginMeters)
        guard from < to else { return }
        func point(_ profile: LapProfile, _ distance: Double) -> SIMD2<Double>? {
            profile.position(atDistance: distance).map { plane.point(latitude: $0.latitude, longitude: $0.longitude) }
        }
        let distances = Array(stride(from: from, through: to, by: Self.stepMeters))
        reference = distances.compactMap { point(analysis.reference, $0) }
        lap = distances.compactMap { point(analysis.lap, analysis.delta.lapDistance(atReferenceDistance: $0)) }
        // The other laps by distance: same session, same line to a metre, which is the point.
        self.others = others.map { other in distances.compactMap { point(other, $0) } }
        mark(comparison.reference, isReference: true) { point(analysis.reference, $0) }
        mark(comparison.lap, isReference: false) { point(analysis.lap, $0) }
        if let road {
            let driven = Driven(road: road, lap: analysis.lap)
            let ends = [from, to].map { driven.foot(analysis.delta.lapDistance(atReferenceDistance: $0))?.distance }
            if let begin = ends[0], let end = ends[1], end > begin { draw(road, from: begin, to: end, on: plane) }
            if gps?.rating == .poor, hasRoad {
                (edges, surface, isPartOfTheRoadUnknown, isRoadLeftOut) = ([], [], false, true)
            }
            if hasRoad, !isCoarse { room = Self.room(of: comparison, on: driven) }
        }
    }

    /// The least and the most of everything drawn; `nil` for nothing.
    public var bounds: (low: SIMD2<Double>, high: SIMD2<Double>)? { Self.bounds(of: everyLine) }

    var everyLine: [[SIMD2<Double>]] { [reference, lap] + others + edges.map(\.points) }

    static func bounds(of all: [[SIMD2<Double>]]) -> (low: SIMD2<Double>, high: SIMD2<Double>)? {
        guard let first = all.lazy.flatMap(\.self).first else { return nil }
        var (low, high) = (first, first)
        for line in all {
            for point in line {
                low = pointwiseMin(low, point)
                high = pointwiseMax(high, point)
            }
        }
        return (low, high)
    }

    private mutating func mark(
        _ metrics: CornerMetrics, isReference: Bool, at point: (Double) -> SIMD2<Double>?
    ) {
        let apex = metrics.corner.apexDistance
        if let brake = metrics.brakePointMeters, let place = point(apex - brake) {
            marks.append(Mark(point: place, kind: .brakePoint, isReference: isReference))
        }
        if let place = point(apex + metrics.minimumSpeedMeters) {
            marks.append(Mark(point: place, kind: .slowest, isReference: isReference))
        }
    }
}

// MARK: - The road

extension CornerPicture {
    /// A lap on the road built from its own session.
    private struct Driven {
        let road: TrackModel
        let lap: LapProfile

        /// Where on the road the lap is `distance` metres into it.
        func foot(_ distance: Double) -> (distance: Double, lateral: Double)? {
            guard lap.lengthMeters > 0, let place = lap.position(atDistance: distance) else { return nil }
            return road.nearest(
                to: road.plane.point(latitude: place.latitude, longitude: place.longitude),
                around: distance / lap.lengthMeters * road.lengthMeters, within: searchMeters)
        }
    }

    /// The real edges from `begin` metres round the road to `end`.
    private mutating func draw(_ road: TrackModel, from begin: Double, to end: Double, on plane: TrackModel.Plane) {
        // Closer than the road's own samples: round the outside of a hairpin they are far apart.
        let between = stride(from: begin.rounded(.down) + 1, to: end, by: 1)
        let samples = ([begin] + between + [end]).map(road.sample(atDistance:))
        func place(_ sample: TrackModel.Sample, _ side: TrackEdges.Side) -> SIMD2<Double> {
            let heading = sample.heading * .pi / 180
            let metres = sample.edge(side)?.metres ?? 0
            let at = road.plane.coordinate(
                at: sample.point + SIMD2(cos(heading), -sin(heading)) * (side == .right ? metres : -metres))
            return plane.point(latitude: at.latitude, longitude: at.longitude)
        }
        for side in [TrackEdges.Side.left, .right] {
            let pieces = Self.pieces(samples.map { $0.standing(side) })
            edges += pieces.map { piece in
                Edge(
                    side: side, points: samples[piece.places].map { place($0, side) },
                    isUncertain: piece.standing == .uncertain)
            }
        }
        isPartOfTheRoadUnknown =
            hasRoad && samples.contains { $0.leftEdge == nil || $0.rightEdge == nil }
        let whole = samples.map { sample -> EdgeOffsets.Standing in
            sample.leftEdge == nil || sample.rightEdge == nil ? .estimated : .known
        }
        surface = Self.pieces(whole).map { piece in
            samples[piece.places].map { place($0, .left) } + samples[piece.places].reversed().map { place($0, .right) }
        }
    }

    private static func room(of comparison: CornerComparison, on driven: Driven) -> [Room] {
        let inside: TrackEdges.Side = comparison.reference.corner.turnsRight ? .right : .left
        let lapCorner = comparison.lap.corner
        return [
            (RoomPlace.apex, lapCorner.apexDistance, inside),
            (.exit, lapCorner.endDistance, inside == .right ? .left : .right),
        ].compactMap { place, distance, side in
            guard let foot = driven.foot(distance) else { return nil }
            let sample = driven.road.sample(atDistance: foot.distance)
            // Out in a field there is no saying how much road was left.
            guard foot.lateral > -sample.leftWidth - besideTheRoadMeters,
                foot.lateral < sample.rightWidth + besideTheRoadMeters,
                let edge = sample.edge(side), !edge.isUncertain
            else { return nil }
            let metres = edge.metres + (side == .right ? -foot.lateral : foot.lateral)
            return metres > groundErrorMeters ? Room(place: place, metres: metres) : nil
        }
    }

    /// The runs of steps from one place to the next that are as well known as each other, those that are only
    /// estimated left out. Neighbours share the place between them, so an edge has no hole where its standing
    /// changes.
    static func pieces(_ standings: [EdgeOffsets.Standing])
        -> [(places: ClosedRange<Int>, standing: EdgeOffsets.Standing)]
    {
        var pieces: [(places: ClosedRange<Int>, standing: EdgeOffsets.Standing)] = []
        for (index, pair) in zip(standings, standings.dropFirst()).enumerated() {
            let standing = max(pair.0, pair.1)
            guard standing != .estimated else { continue }
            if let last = pieces.last, last.standing == standing, last.places.upperBound == index {
                pieces[pieces.count - 1].places = last.places.lowerBound...(index + 1)
            } else {
                pieces.append((index...(index + 1), standing))
            }
        }
        return pieces
    }
}

extension TrackModel.Sample {
    func edge(_ side: TrackEdges.Side) -> TrackModel.RealEdge? { side == .left ? leftEdge : rightEdge }

    func standing(_ side: TrackEdges.Side) -> EdgeOffsets.Standing {
        edge(side).map { $0.isUncertain ? .uncertain : .known } ?? .estimated
    }
}
