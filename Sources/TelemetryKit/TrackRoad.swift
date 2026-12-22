import Foundation

/// A circuit's tarmac between its measured edges (#918), as a map draws it: place after place in the order
/// they are driven, wherever both edges are known.
///
/// The edges themselves and not Replay's road, which goes out to laps driven beyond them, and never its
/// estimate: where a side is not known there is no road here, and a map draws its line. A stretch the
/// measuring was not sure of is measured all the same, so it is road, and says so.
public struct TrackRoad: Sendable {
    /// The two edges beside one place of the lap the road is laid along.
    public struct Place: Sendable, Equatable {
        /// Metres into that lap.
        public var distance: Double
        /// When that lap was here, in the session's time.
        public var time: Double
        public var left: GeoPoint
        public var right: GeoPoint
        public var isUncertain: Bool
    }

    /// Metres from one place to the next. Closer than the road's samples: round the outside of a hairpin
    /// they are far apart.
    public static let stepMeters = 2.0
    /// The longest stretch without an edge that is still road when it is known either side: where a
    /// perpendicular passed between two points of it, and not where nobody could see it.
    static let bridgedMeters = 20.0
    /// How far beyond an edge nobody is on this road any more, however short a time they are there.
    static let offMeters = 10.0
    /// How far beyond an edge the GPS alone can put a car that is on the road.
    static let errorMeters = 3.0
    /// How long a car stays further than that beyond an edge, along its way, before it is on a road of its own:
    /// one that ran wide is back sooner, and a pit lane goes on, though a wall may be all there is between.
    static let ownRoadMeters = 100.0
    /// How far along the road a place is looked for from where the lap's distance puts it.
    static let searchMeters = 100.0

    /// The stretches of road, each in driving order.
    public let pieces: [[Place]]
    /// Whether the road is one piece that leads on to itself, all the way round.
    public let isWhole: Bool
    public let lengthMeters: Double

    private let model: TrackModel
    /// Every place round the lap, `nil` where a side is not known.
    private let sides: [Sides?]

    /// Metres from the lap's line out to each edge.
    struct Sides: Equatable {
        var left: Double
        var right: Double
        var isUncertain: Bool
    }

    /// The road along the session's reference lap. `nil` with no complete lap, and where `edges` are not
    /// beside it on both sides anywhere: another circuit's, or another configuration's.
    public init?(session: TelemetrySession, edges: TrackEdges) {
        guard let lap = Sectors.referenceLap(in: session),
            let profile = LapProfile(
                window: .init(start: lap.start, end: lap.end ?? lap.start), in: session, label: "Lap \(lap.number)",
                roles: [], lapNumber: lap.number),
            let model = TrackModel.make(reference: profile, edges: edges)
        else { return nil }
        let count = Int(model.lengthMeters / Self.stepMeters)
        let samples = (0..<count).map { model.sample(atDistance: Double($0) * Self.stepMeters) }
        let sides = Self.bridged(
            samples.map { sample -> Sides? in
                guard let left = sample.leftEdge, let right = sample.rightEdge, left.metres + right.metres > 0
                else { return nil }
                return Sides(
                    left: left.metres, right: right.metres, isUncertain: left.isUncertain || right.isUncertain)
            }, isClosed: model.isClosed)
        let places = zip(samples, sides).enumerated().map { index, pair -> Place? in
            guard let sides = pair.1 else { return nil }
            func edge(_ metresRight: Double) -> GeoPoint {
                let heading = pair.0.heading * .pi / 180
                let at = model.plane.coordinate(
                    at: pair.0.point + SIMD2(cos(heading), -sin(heading)) * metresRight)
                return GeoPoint(latitude: at.latitude, longitude: at.longitude)
            }
            let distance = Double(index) * Self.stepMeters
            return Place(
                distance: distance, time: lap.start + profile.elapsed(atDistance: distance), left: edge(-sides.left),
                right: edge(sides.right), isUncertain: sides.isUncertain)
        }
        let pieces = Self.pieces(places, isClosed: model.isClosed)
        guard !pieces.isEmpty else { return nil }
        self.pieces = pieces
        self.sides = sides
        self.model = model
        isWhole = model.isClosed && sides.allSatisfy { $0 != nil }
        lengthMeters = model.lengthMeters
    }

    /// Whether any of it was measured without being sure.
    public var isPartUncertain: Bool { pieces.contains { $0.contains(where: \.isUncertain) } }

    /// How much of the lap has road, 0 to 1.
    public var share: Double { Double(sides.count { $0 != nil }) / Double(max(1, sides.count)) }

    /// The parts of a car's way, `trace`, that this road is not the picture of: the pit lane, the paddock, and
    /// wherever no road is known. Each begins at the last place between the edges and ends at the next one, so
    /// that a line drawn along it leaves the road and comes back to it.
    ///
    /// A whole departure is judged at once. One place says little: a few metres beyond an edge is a car run
    /// wide, the GPS, or the pit lane behind a wall, and how long it lasts tells them apart.
    public func departures(of trace: [GeoPoint]) -> [Range<Int>] {
        let places = trace.map { model.plane.point(latitude: $0.latitude, longitude: $0.longitude) }
        let beyond = places.map(metresBeyond)
        return beyond.indices.split { beyond[$0] == 0 }.compactMap { run in
            guard let first = run.first, let last = run.last else { return nil }
            let isGone = run.contains { (beyond[$0] ?? .infinity) > Self.offMeters }
            let apart = run.dropFirst().reduce(0.0) { sum, index in
                guard let from = beyond[index - 1], let to = beyond[index], min(from, to) > Self.errorMeters
                else { return sum }
                let step = places[index] - places[index - 1]
                return sum + (step * step).sum().squareRoot()
            }
            guard isGone || apart > Self.ownRoadMeters else { return nil }
            return max(0, first - 1)..<min(trace.count, last + 2)
        }
    }

    /// How far beyond the nearer edge `point` is: 0 between them, and `nil` where no road is known.
    private func metresBeyond(_ point: SIMD2<Double>) -> Double? {
        guard let near = model.place(near: point) else { return nil }
        let index = Int((near.distance / Self.stepMeters).rounded())
        guard let sides = sides[model.isClosed ? index % sides.count : min(index, sides.count - 1)] else { return nil }
        return max(0, -sides.left - near.lateral, near.lateral - sides.right)
    }

    /// Metres round the road of a place some lap passed `expected` metres round it; `expected` itself where
    /// the road is not near.
    public func distance(of point: GeoPoint, around expected: Double) -> Double {
        let place = model.plane.point(latitude: point.latitude, longitude: point.longitude)
        return model.nearest(to: place, around: expected, within: Self.searchMeters)?.distance ?? expected
    }

    // MARK: - Making it

    /// `sides` with every hole no longer than `bridgedMeters` filled between the places either side of it.
    static func bridged(_ sides: [Sides?], isClosed: Bool) -> [Sides?] {
        let count = sides.count
        guard let known = sides.firstIndex(where: { $0 != nil }) else { return sides }
        var filled = sides
        // From one that is known, so that a hole across the start is one hole.
        var last = known
        for turn in 1...count {
            let index = known + turn
            guard let next = sides[index % count] else { continue }
            let hole = index - last - 1
            let crossesStart = index >= count && last < count
            if hole > 0, Double(hole + 1) * stepMeters <= bridgedMeters, isClosed || !crossesStart,
                let before = sides[last % count]
            {
                for step in 1...hole {
                    let part = Double(step) / Double(hole + 1)
                    filled[(last + step) % count] = Sides(
                        left: before.left + (next.left - before.left) * part,
                        right: before.right + (next.right - before.right) * part,
                        isUncertain: before.isUncertain || next.isUncertain)
                }
            }
            last = index
        }
        return filled
    }

    /// Runs of places. One across the start of a closed lap is one piece; a road all the way round begins
    /// and ends at the same place.
    private static func pieces(_ places: [Place?], isClosed: Bool) -> [[Place]] {
        var pieces = places.split(separator: nil).map { $0.compactMap(\.self) }
        guard isClosed, case let first?? = places.first, case let last?? = places.last else {
            return pieces.filter { $0.count > 1 }
        }
        if pieces.count == 1 {
            pieces[0].append(first)
        } else if pieces.count > 1, last.distance > first.distance {
            pieces[0] = pieces.removeLast() + pieces[0]
        }
        return pieces.filter { $0.count > 1 }
    }
}
