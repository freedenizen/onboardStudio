import Foundation

/// A circuit as a road, built from one lap's GPS (#413): a line every few metres in metres east,
/// north and up of the track's centre, how far the road reaches to its left and right, where the
/// kerbs are, and the corners — what a 3D view draws, and what a replay needs to put a car *on*
/// the road rather than somewhere near it.
///
/// Nothing else here comes from a map. The line is the reference lap's own, the elevation its altitude
/// channel smoothed (GPS altitude wanders by metres), the kerbs the corners `CornerDetector` finds.
/// The line is a racing line and not the middle of the road, so each side has its own width (#917):
/// the road is a circuit's usual width, placed so the line is at the outside edge into a corner, at
/// the inside edge at its apex and at the outside edge again on the way out, and then moved or
/// widened wherever the laps driven on it say otherwise. That is an estimate. Laps show only the
/// tarmac somebody used, so the true width, and an edge nobody went near, are not in it. Where the
/// circuit's definition has its real edges (#918) the road is drawn at those instead. A
/// circuit the catalogue knows and one it does not build the same way.
public struct TrackModel: Sendable {
    /// Metres east and north of a fixed point: flat enough for a circuit, the same constants
    /// `PositionMatcher` and `LapDetector` use so a gate, a line and a road agree.
    public struct Plane: Sendable, Hashable {
        public let latitude0: Double
        public let longitude0: Double
        /// Metres above sea level that reads as 0 up; the lowest smoothed sample.
        public let altitude0: Double

        public init(latitude0: Double, longitude0: Double, altitude0: Double = 0) {
            self.latitude0 = latitude0
            self.longitude0 = longitude0
            self.altitude0 = altitude0
        }

        public var metersPerDegreeLatitude: Double { LocalPlane.metersPerDegreeLatitude }
        public var metersPerDegreeLongitude: Double { LocalPlane.metersPerDegreeLongitude(at: latitude0) }

        /// (east, north) in metres.
        public func point(latitude: Double, longitude: Double) -> SIMD2<Double> {
            SIMD2(
                (longitude - longitude0) * metersPerDegreeLongitude, (latitude - latitude0) * metersPerDegreeLatitude)
        }

        public func coordinate(at point: SIMD2<Double>) -> (latitude: Double, longitude: Double) {
            (latitude0 + point.y / metersPerDegreeLatitude, longitude0 + point.x / metersPerDegreeLongitude)
        }
    }

    /// Where the circuit's real edge is beside a sample (#918), whatever the road is drawn at there.
    public struct RealEdge: Sendable, Hashable {
        /// Metres from the line, out to the edge's own side; less than 0 where the line is beyond it.
        public var metres: Double
        /// Measured without being sure of it.
        public var isUncertain: Bool

        public init(metres: Double, isUncertain: Bool = false) {
            self.metres = metres
            self.isUncertain = isUncertain
        }
    }

    /// One point of the line the road is built along: the reference lap's, not the road's middle.
    public struct Sample: Sendable, Hashable {
        /// Metres east, north and up of the plane's origin.
        public var position: SIMD3<Double>
        /// Direction of travel, degrees clockwise from north.
        public var heading: Double
        /// Metres from the line to the road's left edge, looking the way the lap goes.
        public var leftWidth: Double
        /// Metres from the line to the road's right edge.
        public var rightWidth: Double
        public var kerbLeft: Bool
        public var kerbRight: Bool
        /// The circuit's real edges (#918), `nil` where one is not known. The road is not always at them: it goes
        /// out to laps that drove together beyond one, and is held in where a bend is tight. What says where
        /// the edge is goes by these and not by the widths.
        public var leftEdge: RealEdge?
        public var rightEdge: RealEdge?

        public init(
            position: SIMD3<Double>, heading: Double, leftWidth: Double, rightWidth: Double, kerbLeft: Bool,
            kerbRight: Bool, leftEdge: RealEdge? = nil, rightEdge: RealEdge? = nil
        ) {
            self.position = position
            self.heading = heading
            self.leftWidth = leftWidth
            self.rightWidth = rightWidth
            self.kerbLeft = kerbLeft
            self.kerbRight = kerbRight
            self.leftEdge = leftEdge
            self.rightEdge = rightEdge
        }

        /// (east, north) only.
        public var point: SIMD2<Double> { SIMD2(position.x, position.y) }
    }

    public struct Options: Sendable, Hashable {
        /// Metres between samples of the line.
        public var stepMeters: Double = 4
        /// The road's width where the laps do not show more: the least the FIA asks of a new
        /// permanent circuit, and about what many club circuits state for the whole lap.
        public var defaultWidth: Double = 12
        /// The widest the laps may make the circuit's one width. A stretch where the laps themselves
        /// spread further is still as wide as they were.
        public var maximumWidth: Double = 16
        /// How close another lap must have come to the lap furthest out for the road to reach it:
        /// one lap by itself across the runoff is not road.
        public var lapSupportMeters: Double = 2
        /// How many laps there must be before one of them can be out by itself. With fewer, nothing
        /// says which of them is the odd one, so all count.
        public var lapsNeedingSupport: Int = 3
        /// Metres from the middle of the car, where the GPS is, to the edge it must be inside:
        /// half a car and a little.
        public var edgeMargin: Double = 1.4
        /// Which quantile of the corridor's width round the lap the circuit's width is read from.
        public var circuitWidthQuantile: Double = 0.9
        /// How far across the road, from its outside edge, the line is where a corner begins and
        /// ends, as a fraction of the width.
        public var cornerEntryPosition: Double = 0.15
        /// The same at the apex, still from the outside edge: near the inside one.
        public var cornerApexPosition: Double = 0.85
        /// How far off a corner the other way must be for a corner's exit to run out to the outside
        /// edge as if it stood alone. The nearer it is, the less the exit runs out.
        public var linkedCornerFarMeters: Double = 200
        /// Moving average over each edge, so neither jumps. Much longer and the apex of a short
        /// corner is averaged away.
        public var widthSmoothingMeters: Double = 20
        /// How much of a bend's radius the road may reach to the inside of it; more would fold the
        /// ribbon over itself.
        public var insideRadiusFraction: Double = 0.8
        /// The least the bend's limit leaves on the inside, so the line is always on the road.
        public var minimumSideWidth: Double = 1
        /// Moving average over the altitude; GPS altitude is noisy by metres.
        public var elevationSmoothingMeters: Double = 80
        /// How far from the reference's line another lap may stray and still be the same road.
        public var matchToleranceMeters: Double = 30
        /// How far to the side of the line a circuit's real edge is looked for, and how far out of step
        /// with the lap the edge may come: round the outside of a bend it is longer.
        public var edgeReachMeters: Double = 40
        /// The furthest a real edge may be from the line. No road is this wide to one side; a damaged
        /// edge can be. `maximumWidth` is for what laps suggest and does not hold a real edge in.
        public var maximumRealSideWidth: Double = 30

        public init() {}
    }

    public let plane: Plane
    public let stepMeters: Double
    public let lengthMeters: Double
    /// The closed loop, start/finish first; the last sample is one step short of the first.
    public let samples: [Sample]
    /// The corners of the reference lap, apex order.
    public let corners: [Corner]
    /// Whether the up axis means anything: the reference lap carried altitude.
    public let hasElevation: Bool
    /// The grid `nearest(to:)` searches: sample indices by 20 m cell.
    private let cells: [SIMD2<Int>: [Int]]
    private static let cellMeters = 20.0

    /// The road along the reference lap's line. `laps` are the lines driven on it, which measure
    /// where the road must be; the reference itself may be among them. They should be laps of the
    /// reference's own session, since each session's GPS has an offset of its own. `nil` without
    /// position.
    ///
    /// `edges` are the circuit's real ones, when its definition has them (#918): the road ends there
    /// wherever they are known, and is the estimate elsewhere.
    public static func make(
        reference: LapProfile, laps: [LapProfile] = [], edges known: TrackEdges? = nil, options: Options = Options()
    ) -> TrackModel? {
        guard let latitudes = reference.latitude, let longitudes = reference.longitude, reference.count >= 4,
            reference.lengthMeters >= options.stepMeters * 4
        else { return nil }
        let step = max(1, options.stepMeters)
        let count = max(4, Int((reference.lengthMeters / step).rounded(.down)))
        let distances = (0..<count).map { Double($0) * step }
        let plane = Plane(
            latitude0: latitudes.reduce(0, +) / Double(latitudes.count),
            longitude0: longitudes.reduce(0, +) / Double(longitudes.count))
        guard let line = centreline(of: reference, at: distances, on: plane) else { return nil }
        let (ups, altitude0) = elevation(of: reference, at: distances, step: step, options: options)
        let corners = CornerDetector.corners(of: reference)
        let offsets = offsets(of: laps, from: reference, at: distances, options: options)
        var road = edges(of: reference, offsets: offsets, corners: corners, at: distances, options: options)
        var real = [RealEdges.Pair](repeating: .init(), count: count)
        if let known {
            (road, real) = Self.road(
                road, movedTo: known,
                line: Line(points: line.points, headings: line.headings, plane: plane, step: step),
                driven: drivenTogether(offsets, options: options), options: options)
        }
        let edges = limited(road, toTheInsideOf: line.headings, step: step, options: options)
        let length = Double(count) * step
        let kerbs = kerbs(for: corners, at: distances, lap: length)
        let samples = (0..<count).map { index in
            Sample(
                position: SIMD3(line.points[index].x, line.points[index].y, ups[index]), heading: line.headings[index],
                leftWidth: -edges[index].left, rightWidth: edges[index].right, kerbLeft: kerbs.left[index],
                kerbRight: kerbs.right[index], leftEdge: real[index].left, rightEdge: real[index].right)
        }
        return TrackModel(
            plane: Plane(latitude0: plane.latitude0, longitude0: plane.longitude0, altitude0: altitude0),
            stepMeters: step, lengthMeters: length, samples: samples, corners: corners,
            hasElevation: reference.has(.altitude))
    }

    /// A road from samples already worked out: what `make` ends with, and what a test or a
    /// mesh builder that lifts the road a little starts from.
    public init(
        plane: Plane, stepMeters: Double, lengthMeters: Double, samples: [Sample], corners: [Corner],
        hasElevation: Bool
    ) {
        self.plane = plane
        self.stepMeters = stepMeters
        self.lengthMeters = lengthMeters
        self.samples = samples
        self.corners = corners
        self.hasElevation = hasElevation
        var cells: [SIMD2<Int>: [Int]] = [:]
        for (index, sample) in samples.enumerated() {
            cells[Self.cell(of: sample.point), default: []].append(index)
        }
        self.cells = cells
    }

    /// The line and its road `distance` metres round the lap (wrapping), interpolated between samples.
    public func sample(atDistance distance: Double) -> Sample {
        let count = samples.count
        guard count > 1 else { return samples[0] }
        var wrapped = distance.truncatingRemainder(dividingBy: lengthMeters)
        if wrapped < 0 { wrapped += lengthMeters }
        let lower = min(Int(wrapped / stepMeters), count - 1)
        let upper = (lower + 1) % count
        let fraction = min(max((wrapped - Double(lower) * stepMeters) / stepMeters, 0), 1)
        let a = samples[lower]
        let b = samples[upper]
        var turn = b.heading - a.heading
        if turn > 180 { turn -= 360 }
        if turn < -180 { turn += 360 }
        return Sample(
            position: a.position + (b.position - a.position) * fraction,
            heading: (a.heading + turn * fraction + 360).truncatingRemainder(dividingBy: 360),
            leftWidth: a.leftWidth + (b.leftWidth - a.leftWidth) * fraction,
            rightWidth: a.rightWidth + (b.rightWidth - a.rightWidth) * fraction, kerbLeft: a.kerbLeft,
            kerbRight: a.kerbRight,
            leftEdge: RealEdge.between(a.leftEdge, b.leftEdge, fraction),
            rightEdge: RealEdge.between(a.rightEdge, b.rightEdge, fraction))
    }

    /// Where on the road a point is: metres round the lap of the nearest piece of the line, and
    /// metres right (+) or left (−) of the line (not of the road's middle). Searched by cell, so a lap of points costs nothing much.
    public func nearest(to point: SIMD2<Double>) -> (distance: Double, lateral: Double) {
        place(near: point) ?? (0, 0)
    }

    /// As `nearest(to:)`, and `nil` where no piece of the line is within some 160 m.
    func place(near point: SIMD2<Double>) -> (distance: Double, lateral: Double)? {
        let home = Self.cell(of: point)
        var nearIndex: Int?
        var nearSquared = Double.infinity
        var reach = 1
        while nearIndex == nil, reach <= 8 {
            for dx in -reach...reach {
                for dy in -reach...reach {
                    for index in cells[SIMD2(home.x + dx, home.y + dy)] ?? [] {
                        let delta = samples[index].point - point
                        let squared = delta.x * delta.x + delta.y * delta.y
                        if squared < nearSquared {
                            nearIndex = index
                            nearSquared = squared
                        }
                    }
                }
            }
            reach += 1
        }
        guard let near = nearIndex else { return nil }
        // Project onto the better of the two segments touching the nearest sample.
        var best = Foot(distance: Double(near) * stepMeters, lateral: 0, squared: .infinity)
        for start in [(near - 1 + samples.count) % samples.count, near] {
            if let foot = foot(of: point, onSegmentFrom: start), foot.squared < best.squared { best = foot }
        }
        return (best.distance, best.lateral)
    }

    /// Whether the last sample leads on to the first, as on a circuit and not on a hill climb.
    public var isClosed: Bool {
        guard samples.count > 3, let first = samples.first, let last = samples.last else { return false }
        let ends = first.point - last.point
        return (ends * ends).sum().squareRoot() <= TrackEdges.longestStep
    }

    /// As `nearest(to:)`, looking only within `reach` metres along the road of `expected`: where the circuit
    /// runs beside itself or crosses itself, the nearest road can be another piece of it. The distance is not
    /// wrapped, so it can be before the start or past the lap's length; `nil` off the end of an open course.
    public func nearest(to point: SIMD2<Double>, around expected: Double, within reach: Double)
        -> (distance: Double, lateral: Double)?
    {
        let (count, isClosed) = (samples.count, isClosed)
        func wrapped(_ index: Int) -> Int? {
            if isClosed { return (index % count + count) % count }
            return samples.indices.contains(index) ? index : nil
        }
        let (middle, away) = (Int((expected / stepMeters).rounded()), Int((reach / stepMeters).rounded(.up)))
        let near = (middle - away...middle + away).compactMap { index -> (index: Int, squared: Double)? in
            wrapped(index).map { place in
                let delta = samples[place].point - point
                return (index, (delta * delta).sum())
            }
        }.min { $0.squared < $1.squared }
        guard let near else { return nil }
        // The better of the two segments touching it.
        let feet = [near.index - 1, near.index].compactMap { index -> (distance: Double, foot: Foot)? in
            guard let start = wrapped(index), wrapped(index + 1) != nil,
                let foot = foot(of: point, onSegmentFrom: start)
            else { return nil }
            return (foot.distance + Double(index - start) * stepMeters, foot)
        }
        return feet.min { $0.foot.squared < $1.foot.squared }.map { ($0.distance, $0.foot.lateral) }
    }

    private struct Foot {
        var distance: Double
        var lateral: Double
        var squared: Double
    }

    /// Where `point` falls on the segment from sample `start` to the next: metres round the lap,
    /// metres right (+) or left (−), and how far away squared.
    private func foot(of point: SIMD2<Double>, onSegmentFrom start: Int) -> Foot? {
        let a = samples[start].point
        let b = samples[(start + 1) % samples.count].point
        let segment = b - a
        let lengthSquared = segment.x * segment.x + segment.y * segment.y
        guard lengthSquared > 0 else { return nil }
        let t = min(max(((point - a).x * segment.x + (point - a).y * segment.y) / lengthSquared, 0), 1)
        let offset = point - (a + segment * t)
        let squared = offset.x * offset.x + offset.y * offset.y
        // Right of the direction of travel is positive: the cross product's sign, flipped.
        let lateral = (segment.x * offset.y - segment.y * offset.x) < 0 ? sqrt(squared) : -sqrt(squared)
        return Foot(distance: Double(start) * stepMeters + t * stepMeters, lateral: lateral, squared: squared)
    }

    /// Up at the nearest piece of road to `point`.
    public func elevation(at point: SIMD2<Double>) -> Double {
        sample(atDistance: nearest(to: point).distance).position.z
    }

    // MARK: - Helpers

    private static func cell(of point: SIMD2<Double>) -> SIMD2<Int> {
        SIMD2(Int((point.x / cellMeters).rounded(.down)), Int((point.y / cellMeters).rounded(.down)))
    }
}

// MARK: - Building the road

extension TrackModel {
    /// The reference's position and heading at each distance, on the plane.
    static func centreline(of reference: LapProfile, at distances: [Double], on plane: Plane)
        -> (points: [SIMD2<Double>], headings: [Double])?
    {
        var points: [SIMD2<Double>] = []
        var headings: [Double] = []
        points.reserveCapacity(distances.count)
        headings.reserveCapacity(distances.count)
        for distance in distances {
            guard let position = reference.position(atDistance: distance) else { return nil }
            points.append(plane.point(latitude: position.latitude, longitude: position.longitude))
            headings.append(reference.heading(atDistance: distance) ?? 0)
        }
        return (points, headings)
    }

    /// Up at each distance: the altitude channel smoothed round the loop, levelled so the lap
    /// closes, lifted so the lowest point is 0; all 0 without altitude. Also the altitude that 0 is.
    static func elevation(of reference: LapProfile, at distances: [Double], step: Double, options: Options)
        -> (ups: [Double], altitude0: Double)
    {
        guard reference.has(.altitude) else { return ([Double](repeating: 0, count: distances.count), 0) }
        let raw = distances.map { reference.value(of: .altitude, atDistance: $0) ?? 0 }
        var smoothed = circularMovingAverage(raw, window: Int((options.elevationSmoothingMeters / step).rounded()))
        let count = smoothed.count
        if let first = smoothed.first, let last = smoothed.last, count > 1 {
            let drift = last - first
            for index in smoothed.indices { smoothed[index] -= drift * Double(index) / Double(count - 1) }
        }
        let altitude0 = smoothed.min() ?? 0
        return (smoothed.map { $0 - altitude0 }, altitude0)
    }

    /// Kerbs at each distance: the inside of a corner from entry to apex, the outside from apex
    /// to exit.
    static func kerbs(for corners: [Corner], at distances: [Double], lap: Double) -> (left: [Bool], right: [Bool]) {
        var left = [Bool](repeating: false, count: distances.count)
        var right = [Bool](repeating: false, count: distances.count)
        for corner in corners {
            for (index, distance) in distances.enumerated() {
                if within(distance, from: corner.startDistance, to: corner.apexDistance, lap: lap) {
                    if corner.turnsRight { right[index] = true } else { left[index] = true }
                }
                if within(distance, from: corner.apexDistance, to: corner.endDistance, lap: lap) {
                    if corner.turnsRight { left[index] = true } else { right[index] = true }
                }
            }
        }
        return (left, right)
    }

    /// Whether `distance` lies on the way round from `from` to `to`, which may cross the line.
    static func within(_ distance: Double, from: Double, to: Double, lap: Double) -> Bool {
        if from <= to { return distance >= from && distance <= to }
        return distance >= from || distance <= to
    }

    /// A moving average that wraps round the loop, so the start/finish is no seam.
    static func circularMovingAverage(_ values: [Double], window: Int) -> [Double] {
        let count = values.count
        guard count > 0, window > 1 else { return values }
        let half = min(window / 2, count / 2)
        return (0..<count).map { index in
            var sum = 0.0
            for offset in -half...half { sum += values[((index + offset) % count + count) % count] }
            return sum / Double(2 * half + 1)
        }
    }
}
