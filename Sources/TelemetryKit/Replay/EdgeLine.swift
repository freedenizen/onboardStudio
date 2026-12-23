import Foundation

/// A lap's line as places to stand and look sideways from (#918): a station every few metres, each with
/// the way to its right. Measuring a circuit's edges and adjusting them by hand both work in metres to
/// the side of it.
public struct EdgeLine: Sendable, Equatable {
    /// How far to either side of a station laps together drove, half a car included, metres. Either can
    /// be negative, where every lap ran to one side of the line.
    public struct Driven: Sendable, Equatable {
        public var left: Double
        public var right: Double
    }

    public let plane: TrackModel.Plane
    /// Metres east and north on the plane, in driving order.
    public let points: [SIMD2<Double>]
    /// A metre to the right of travel at each.
    public let rights: [SIMD2<Double>]
    /// Metres between stations.
    public let step: Double
    /// Whether the last station leads on to the first, as on a circuit and not on a hill climb.
    public let isClosed: Bool
    /// `nil` where no two laps were near each other, or not as many as it takes.
    public let driven: [Driven?]

    public var count: Int { points.count }

    /// The stations along `reference`, as many and as far apart as `TrackModel` has samples of it. `laps`
    /// say where the road was `driven`: as far as two of them, or `agreeing` as a share of those that could be laid on the
    /// line where that is more, were near each other. One with a position that is no number is left out. `nil` without
    /// position.
    public init?(
        reference: LapProfile, laps: [LapProfile], agreeing: Double = 0,
        options: TrackModel.Options = TrackModel.Options()
    ) {
        guard Self.isSound(reference), let latitudes = reference.latitude, let longitudes = reference.longitude,
            reference.lengthMeters >= options.stepMeters * 4
        else { return nil }
        let step = max(1, options.stepMeters)
        let count = max(4, Int((reference.lengthMeters / step).rounded(.down)))
        let distances = (0..<count).map { Double($0) * step }
        let plane = TrackModel.Plane(
            latitude0: latitudes.reduce(0, +) / Double(latitudes.count),
            longitude0: longitudes.reduce(0, +) / Double(longitudes.count))
        guard let points = TrackModel.centreline(of: reference, at: distances, on: plane)?.points else { return nil }
        let offsets = TrackModel.offsets(
            of: laps.filter(Self.isSound), from: reference, at: distances, options: options)
        self.init(
            plane: plane, points: points, step: step,
            driven: TrackModel.drivenTogether(offsets, agreeing: agreeing, options: options).map { span in
                span.map { Driven(left: -$0.left, right: $0.right) }
            })
    }

    /// Stations already worked out. Closed when the ends are no further apart than an edge may step.
    public init(plane: TrackModel.Plane, points: [SIMD2<Double>], step: Double, driven: [Driven?]? = nil) {
        self.plane = plane
        self.points = points
        self.step = step
        self.driven = driven ?? [Driven?](repeating: nil, count: points.count)
        let ends = (points.first ?? SIMD2()) - (points.last ?? SIMD2())
        let isClosed = points.count > 3 && (ends * ends).sum().squareRoot() <= TrackEdges.longestStep
        self.isClosed = isClosed
        // Across two stations either way: one step of a GPS line can point anywhere.
        rights = points.indices.map { index in
            func at(_ offset: Int) -> SIMD2<Double> {
                let place = index + offset
                return points[
                    isClosed ? (place + points.count) % points.count : min(max(place, 0), points.count - 1)]
            }
            let along = at(2) - at(-2)
            let length = (along * along).sum().squareRoot()
            return length > 0 ? SIMD2(along.y, -along.x) / length : SIMD2(1, 0)
        }
    }

    private static func isSound(_ profile: LapProfile) -> Bool {
        guard let latitude = profile.latitude, let longitude = profile.longitude, profile.count >= 4 else {
            return false
        }
        return latitude.allSatisfy { abs($0) <= 90 } && longitude.allSatisfy { abs($0) <= 180 }
    }

    /// The station `offset` on from `index`, round the loop; `nil` off the end of an open line.
    public func station(_ index: Int, movedBy offset: Int) -> Int? {
        let place = index + offset
        guard isClosed else { return points.indices.contains(place) ? place : nil }
        return (place % count + count) % count
    }

    /// Where `metres` to `side` of a station is.
    public func point(_ side: TrackEdges.Side, _ metres: Double, at index: Int) -> SIMD2<Double> {
        points[index] + rights[index] * (side == .right ? metres : -metres)
    }

    public func place(_ side: TrackEdges.Side, _ metres: Double, at index: Int) -> GeoPoint {
        let place = plane.coordinate(at: point(side, metres, at: index))
        return GeoPoint(latitude: place.latitude, longitude: place.longitude)
    }

    /// The runs of stations `isIn` is true of, each as its first and how many; one across the join of a
    /// loop is one run.
    public func runs(where isIn: (Int) -> Bool) -> [(first: Int, count: Int)] {
        let inside = points.indices.map(isIn)
        guard let gap = inside.firstIndex(of: false) else { return inside.isEmpty ? [] : [(0, count)] }
        let start = isClosed ? gap : 0
        var runs: [(first: Int, count: Int)] = []
        var wasInside = false
        for turn in 0..<count {
            let index = (start + turn) % count
            if inside[index] {
                if wasInside { runs[runs.count - 1].count += 1 } else { runs.append((index, 1)) }
            }
            wasInside = inside[index]
        }
        return runs
    }
}
