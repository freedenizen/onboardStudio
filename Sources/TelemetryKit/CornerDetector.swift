import Foundation

/// A stretch of a lap where the track turns consistently one way.
///
/// Distances are metres into the lap, so a corner found on one lap names the same piece of
/// tarmac on every other lap of the same session.
public struct Corner: Sendable, Equatable, Codable {
    public let startDistance: Double
    public let endDistance: Double
    /// The tightest point of the turn — where a circuit diagram would put the apex.
    public let apexDistance: Double
    /// Total heading change through the corner in degrees; positive turns right (clockwise).
    public let headingChangeDegrees: Double
    /// The lap these distances are into, needed to measure a corner that spans the line.
    public let lapLengthMeters: Double
    /// Where the apex is on the ground, degrees; `nil` for a corner placed by distance alone, such
    /// as the reference's corners carried onto another lap. A distance into the lap names a
    /// different place on a lap that is longer or starts elsewhere; a position does not, which
    /// is what keeps a turn's name on its turn (#548).
    public var apexLatitude: Double?
    public var apexLongitude: Double?
    /// The corner on the ground from where it begins to where it ends, a point every
    /// `CornerDetector.traceSpacingMeters`; empty for a corner placed by distance alone. The apex of a
    /// long constant-radius bend moves along it by tens of metres from lap to lap, so a turn's name
    /// is matched against the whole bend and not one point of it.
    public var trace: [GeoPoint]

    public init(
        startDistance: Double, endDistance: Double, apexDistance: Double, headingChangeDegrees: Double,
        lapLengthMeters: Double, apexLatitude: Double? = nil, apexLongitude: Double? = nil, trace: [GeoPoint] = []
    ) {
        self.startDistance = startDistance
        self.endDistance = endDistance
        self.apexDistance = apexDistance
        self.headingChangeDegrees = headingChangeDegrees
        self.lapLengthMeters = lapLengthMeters
        self.apexLatitude = apexLatitude
        self.apexLongitude = apexLongitude
        self.trace = trace
    }

    private enum CodingKeys: String, CodingKey {
        case startDistance, endDistance, apexDistance, headingChangeDegrees, lapLengthMeters
        case apexLatitude, apexLongitude, trace
    }

    /// Anything written before corners had a place on the ground (#548) reads with none.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startDistance = try c.decode(Double.self, forKey: .startDistance)
        endDistance = try c.decode(Double.self, forKey: .endDistance)
        apexDistance = try c.decode(Double.self, forKey: .apexDistance)
        headingChangeDegrees = try c.decode(Double.self, forKey: .headingChangeDegrees)
        lapLengthMeters = try c.decode(Double.self, forKey: .lapLengthMeters)
        apexLatitude = try c.decodeIfPresent(Double.self, forKey: .apexLatitude)
        apexLongitude = try c.decodeIfPresent(Double.self, forKey: .apexLongitude)
        trace = try c.decodeIfPresent([GeoPoint].self, forKey: .trace) ?? []
    }

    public var turnsRight: Bool { headingChangeDegrees > 0 }

    /// A corner sitting on the start/finish line begins near the end of the lap and finishes
    /// just after it, so its end reads as *before* its start.
    ///
    /// Every distance stays inside `0..<lapLengthMeters`. Letting the end run past the lap
    /// instead would put it in a different coordinate system from the apex, and the apex is what
    /// corners are sorted by — a wrapped corner would then sort early while carrying an
    /// out-of-range end, and `straightMidpoints` would pair that end with the next corner's start
    /// and site a straight in the middle of the circuit.
    public var wrapsStartFinish: Bool { endDistance < startDistance }

    public var lengthMeters: Double {
        wrapsStartFinish ? endDistance + lapLengthMeters - startDistance : endDistance - startDistance
    }
}

/// Finds the corners of a lap from the curvature of its GPS trace.
///
/// Used to keep a sector boundary off a corner (`SectorMode.cornerAware`) and to number the
/// corners on the track map. Nothing here knows the circuit: the only input is where the car
/// went, so it works on an unmapped venue and on an autocross.
public enum CornerDetector {
    public struct Options: Sendable, Hashable {
        /// The trace is resampled to this spacing before curvature is measured, which makes the
        /// result independent of the logger's sample rate.
        public var stepMeters: Double
        /// Curvature is averaged over this much track. Without it GPS noise makes every straight
        /// a series of tiny corners.
        public var smoothingMeters: Double
        /// A turn tighter than this radius counts as a corner. 250 m keeps a motorway-speed kink
        /// out and a fast sweeper in.
        public var cornerRadiusMeters: Double
        /// Turns the same way separated by less track than this are one corner, so an esses is
        /// not reported as four.
        public var minStraightMeters: Double
        /// A corner must turn at least this much in total, which drops lane changes and wander.
        public var minTurnDegrees: Double

        public init(
            stepMeters: Double = 5,
            smoothingMeters: Double = 25,
            cornerRadiusMeters: Double = 250,
            minStraightMeters: Double = 40,
            minTurnDegrees: Double = 25
        ) {
            self.stepMeters = max(1, stepMeters)
            self.smoothingMeters = max(0, smoothingMeters)
            self.cornerRadiusMeters = max(1, cornerRadiusMeters)
            self.minStraightMeters = max(0, minStraightMeters)
            self.minTurnDegrees = max(0, minTurnDegrees)
        }

        /// Curvature at which a turn becomes a corner, in degrees per metre.
        var curvatureThreshold: Double { (180 / .pi) / cornerRadiusMeters }
    }

    /// How far apart the points of `Corner.trace` are, metres.
    public static let traceSpacingMeters = 10.0

    /// The corners of `lap`, in the order they are driven.
    public static func corners(of lap: Lap, in session: TelemetrySession, options: Options = Options()) -> [Corner] {
        guard let path = Path(lap: lap, session: session, step: options.stepMeters) else { return [] }
        return corners(along: path, options: options)
    }

    /// The corners of a profile, which need not be one lap: a rolling lap re-based to the line or
    /// an optimal lap spliced from several has corners like any other.
    public static func corners(of profile: LapProfile, options: Options = Options()) -> [Corner] {
        guard let path = Path(profile: profile, step: options.stepMeters) else { return [] }
        return corners(along: path, options: options)
    }

    // MARK: - The trace, resampled to a fixed distance step

    /// A lap's positions at a uniform spacing, which is what makes curvature comparable between
    /// a slow corner sampled densely and a straight sampled sparsely.
    public struct Path: Sendable {
        /// Distance into the lap of each point, `0, step, 2 * step, …`.
        public let distances: [Double]
        public let latitude: [Double]
        public let longitude: [Double]
        public let step: Double

        public init?(lap: Lap, session: TelemetrySession, step: Double) {
            guard let latChannel = session[.latitude], let lonChannel = session[.longitude],
                let distanceChannel = session[.distance], let end = lap.end, end > lap.start,
                let startDistance = distanceChannel.value(at: lap.start),
                let endDistance = distanceChannel.value(at: end)
            else { return nil }
            let length = endDistance - startDistance
            guard length > step * 4 else { return nil }
            var distances: [Double] = []
            var latitudes: [Double] = []
            var longitudes: [Double] = []
            var travelled = 0.0
            while travelled <= length {
                guard
                    let time = LapComparison.time(
                        atDistance: startDistance + travelled, in: distanceChannel, between: lap.start, and: end),
                    let lat = latChannel.value(at: time), let lon = lonChannel.value(at: time)
                else { break }
                distances.append(travelled)
                latitudes.append(lat)
                longitudes.append(lon)
                travelled += step
            }
            guard distances.count >= 4 else { return nil }
            self.distances = distances
            self.latitude = latitudes
            self.longitude = longitudes
            self.step = step
        }

        /// The profile's positions, re-read at `step` from its finer grid.
        public init?(profile: LapProfile, step: Double) {
            guard profile.hasPosition, profile.lengthMeters > step * 4 else { return nil }
            var distances: [Double] = []
            var latitudes: [Double] = []
            var longitudes: [Double] = []
            var travelled = 0.0
            while travelled <= profile.lengthMeters {
                guard let position = profile.position(atDistance: travelled) else { break }
                distances.append(travelled)
                latitudes.append(position.latitude)
                longitudes.append(position.longitude)
                travelled += step
            }
            guard distances.count >= 4 else { return nil }
            self.distances = distances
            self.latitude = latitudes
            self.longitude = longitudes
            self.step = step
        }

        public var count: Int { distances.count }
        public var length: Double { distances[distances.count - 1] }

        /// Whether the lap comes back to where it started, which a circuit lap does and a
        /// point-to-point stage does not. Only a closed lap may have its curvature wrapped.
        public var isClosed: Bool {
            let gap = DerivedChannels.distance(
                lat1: latitude[0], lon1: longitude[0], lat2: latitude[count - 1], lon2: longitude[count - 1])
            return gap < step * 2
        }
    }

    /// Signed heading change per metre at each point of `path`, positive clockwise. The first and
    /// last entries are zero because a turn needs a step either side of it.
    static func curvature(along path: Path) -> [Double] {
        var headings: [Double] = []
        headings.reserveCapacity(path.count - 1)
        for index in 0..<(path.count - 1) {
            headings.append(
                DerivedChannels.bearing(
                    lat1: path.latitude[index], lon1: path.longitude[index],
                    lat2: path.latitude[index + 1], lon2: path.longitude[index + 1]))
        }
        var result = [Double](repeating: 0, count: path.count)
        guard headings.count >= 2 else { return result }
        for index in 1..<headings.count {
            result[index] = signedDifference(headings[index], headings[index - 1]) / path.step
        }
        // The turn at the start/finish line itself falls between the last step of the lap and the
        // first, so on a closed lap it is not between any two samples and would be missed
        // entirely — a corner on the line would simply not exist.
        if path.isClosed {
            result[0] = signedDifference(headings[0], headings[headings.count - 1]) / path.step
        }
        return result
    }

    /// `a − b` folded into −180…180, so crossing north does not read as a 359° turn.
    static func signedDifference(_ a: Double, _ b: Double) -> Double {
        var diff = (a - b).truncatingRemainder(dividingBy: 360)
        if diff > 180 { diff -= 360 }
        if diff < -180 { diff += 360 }
        return diff
    }

    /// Centred moving average over `window` samples either side.
    ///
    /// `wrapping` runs the window round the ends, which a closed lap needs: a corner on the
    /// start/finish line would otherwise be averaged against only half a window and smoothed
    /// below the threshold that makes it a corner.
    static func smoothed(_ values: [Double], window: Int, wrapping: Bool = false) -> [Double] {
        guard window > 0, values.count > 2 * window else { return values }
        if wrapping {
            let count = values.count
            return values.indices.map { index in
                var total = 0.0
                for offset in -window...window {
                    total += values[((index + offset) % count + count) % count]
                }
                return total / Double(2 * window + 1)
            }
        }
        var prefix = [Double](repeating: 0, count: values.count + 1)
        for index in values.indices { prefix[index + 1] = prefix[index] + values[index] }
        return values.indices.map { index in
            let lower = max(0, index - window)
            let upper = min(values.count, index + window + 1)
            return (prefix[upper] - prefix[lower]) / Double(upper - lower)
        }
    }

    // MARK: - Runs of curvature

    /// A stretch of the path curving the same way, as indices into the resampled trace.
    struct Run {
        var lower: Int
        var upper: Int
        let sign: Double
    }

    static func corners(along path: Path, options: Options) -> [Corner] {
        let raw = curvature(along: path)
        let window = Int((options.smoothingMeters / options.stepMeters / 2).rounded())
        let smooth = smoothed(raw, window: window, wrapping: path.isClosed)
        let threshold = options.curvatureThreshold

        // Maximal runs of the same-signed curvature above the threshold.
        var runs: [Run] = []
        var index = 0
        while index < smooth.count {
            let value = smooth[index]
            guard abs(value) >= threshold else {
                index += 1
                continue
            }
            let sign = value < 0 ? -1.0 : 1.0
            var upper = index
            while upper + 1 < smooth.count, abs(smooth[upper + 1]) >= threshold,
                (smooth[upper + 1] < 0 ? -1.0 : 1.0) == sign
            {
                upper += 1
            }
            runs.append(Run(lower: index, upper: upper, sign: sign))
            index = upper + 1
        }

        // A short straight between two turns the same way is part of one corner, not a gap.
        var merged: [Run] = []
        for run in runs {
            if var last = merged.last, last.sign == run.sign,
                path.distances[run.lower] - path.distances[last.upper] < options.minStraightMeters
            {
                last.upper = run.upper
                merged[merged.count - 1] = last
            } else {
                merged.append(run)
            }
        }

        // A lap is a loop, so a corner sitting on the start/finish line arrives as two runs —
        // one at each end of the array — and neither half turns far enough to count on its own.
        // Joining them is what makes the corner on the line a corner.
        //
        // Only when the lap actually closes. A point-to-point stage that begins in a corner and
        // ends in another the same way has two runs touching the ends too, and fusing those makes
        // one impossible corner spanning the whole stage — taking the real straight between them
        // with it, because the fused corner's end lands before its start.
        if path.isClosed, merged.count > 1, let first = merged.first, let last = merged.last, first.lower == 0,
            last.upper == smooth.count - 1, first.sign == last.sign
        {
            merged.removeLast()
            merged[0] = Run(lower: last.lower, upper: first.upper, sign: first.sign)
        }

        let corners = merged.compactMap { run -> Corner? in
            // A joined run runs off the end of the lap and back round to `upper`.
            let wrapped = run.lower > run.upper
            let indices =
                wrapped ? Array(run.lower..<smooth.count) + Array(0...run.upper) : Array(run.lower...run.upper)
            let change = indices.reduce(0.0) { $0 + raw[$1] * path.step }
            guard abs(change) >= options.minTurnDegrees else { return nil }
            let apex = Self.apex(of: indices, curvature: smooth)
            let every = max(1, Int((Self.traceSpacingMeters / path.step).rounded()))
            let trace = indices.enumerated().compactMap { offset, index in
                offset % every == 0 || offset == indices.count - 1
                    ? GeoPoint(latitude: path.latitude[index], longitude: path.longitude[index]) : nil
            }
            return Corner(
                startDistance: path.distances[run.lower], endDistance: path.distances[run.upper],
                apexDistance: path.distances[apex], headingChangeDegrees: change,
                lapLengthMeters: path.length, apexLatitude: path.latitude[apex], apexLongitude: path.longitude[apex],
                trace: trace)
        }
        // In the order they are met after the start/finish line, which is how a circuit numbers
        // them. Joining a corner across the line can put it either end depending on where its
        // apex fell, so sorting is not optional.
        return corners.sorted { $0.apexDistance < $1.apexDistance }
    }

    /// The tightest point of a corner: the middle one of the samples whose curvature is within a
    /// few per cent of the peak. A constant-radius bend has no single tightest point, and taking
    /// the single highest sample put the apex wherever floating point happened to peak, one end
    /// of the bend as often as not; a run from the first such sample broke at the first numerical
    /// dip. The median of all of them is the middle of a plateau and the peak of a point.
    static func apex(of indices: [Int], curvature: [Double]) -> Int {
        guard let first = indices.first else { return 0 }
        let peak = indices.map { abs(curvature[$0]) }.max() ?? 0
        guard peak > 0 else { return first }
        let plateau = indices.filter { abs(curvature[$0]) >= peak * 0.95 }
        return plateau.isEmpty ? first : plateau[plateau.count / 2]
    }

    /// Midpoints of the straights *between* corners, which is where a sector boundary belongs.
    ///
    /// The pit straight is deliberately absent: it holds the start/finish line, and a sector
    /// boundary a few metres from it would time a sector nobody drives.
    public static func straightMidpoints(between corners: [Corner]) -> [Double] {
        guard corners.count > 1 else { return [] }
        return (0..<(corners.count - 1)).compactMap { index in
            let from = corners[index].endDistance
            let to = corners[index + 1].startDistance
            // A corner that wraps the line leaves the gap before it running backwards; there is
            // no straight to site there, and inventing a midpoint would put a sector boundary
            // somewhere the car never straightens up.
            guard to >= from else { return nil }
            return (from + to) / 2
        }
    }
}
