import Foundation

/// A start/finish (or sector) line defined by a point and the direction of travel across it.
public struct FinishLine: Sendable, Hashable, Codable {
    public var latitude: Double
    public var longitude: Double
    /// Direction of travel when crossing, degrees (0 = north). `nil` accepts any direction.
    public var headingDegrees: Double?
    /// Half-width of the line in meters: crossings farther than this from the point are ignored.
    public var halfWidthMeters: Double
    /// Crossings whose heading differs from `headingDegrees` by more than this are ignored.
    public var headingToleranceDegrees: Double

    public init(
        latitude: Double,
        longitude: Double,
        headingDegrees: Double? = nil,
        halfWidthMeters: Double = 25,
        headingToleranceDegrees: Double = 60
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.headingDegrees = headingDegrees
        self.halfWidthMeters = halfWidthMeters
        self.headingToleranceDegrees = headingToleranceDegrees
    }
}

/// Finds laps by detecting when the GPS track crosses a finish line, with sub-sample timing.
public enum LapDetector {
    public struct Crossing: Sendable, Equatable {
        /// Interpolated time of the crossing (session seconds).
        public let time: Double
        public let headingDegrees: Double
        /// How far to the right of the line's middle the car crossed it, metres; to the left below zero.
        public var offsetMeters = 0.0
    }

    /// Crossing times of `line` in chronological order. The line is the segment perpendicular
    /// to `headingDegrees` (or to the local track direction when heading is nil) through the point.
    /// With a `range`, only of the steps between two samples that are in it, whole or in part.
    public static func crossings(
        latitude: Channel, longitude: Channel, line: FinishLine, in range: ClosedRange<Double>? = nil
    ) -> [Crossing] {
        let steps = Self.steps(of: latitude.times, in: range)
        guard let first = steps.first else { return [] }
        // Local flat projection around the line point (meters).
        let cosLat = cos(line.latitude * .pi / 180)
        func project(_ lat: Double, _ lon: Double) -> (x: Double, y: Double) {
            ((lon - line.longitude) * cosLat * 111_320, (lat - line.latitude) * 110_540)
        }
        var result: [Crossing] = []
        var previous = project(
            latitude.values[first - 1], longitude.value(at: latitude.times[first - 1]) ?? longitude.values[first - 1])
        for index in steps {
            let t0 = latitude.times[index - 1]
            let t1 = latitude.times[index]
            let current = project(latitude.values[index], longitude.value(at: t1) ?? longitude.values[index])
            defer { previous = current }
            let dx = current.x - previous.x
            let dy = current.y - previous.y
            let stepLength = (dx * dx + dy * dy).squareRoot()
            guard stepLength > 0 else { continue }
            // Travel heading of this step (0 = north, clockwise).
            let heading = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            let lineHeading = line.headingDegrees ?? heading
            if line.headingDegrees != nil {
                var diff = abs(heading - lineHeading).truncatingRemainder(dividingBy: 360)
                if diff > 180 { diff = 360 - diff }
                if diff > line.headingToleranceDegrees { continue }
            }
            // Signed distance of both points along the line's normal (the travel direction).
            let nx = sin(lineHeading * .pi / 180)
            let ny = cos(lineHeading * .pi / 180)
            let d0 = previous.x * nx + previous.y * ny
            let d1 = current.x * nx + current.y * ny
            guard d0 < 0, d1 >= 0 else { continue }
            let fraction = d0 / (d0 - d1)
            // Position on the line at the crossing must be within the half-width.
            let cx = previous.x + dx * fraction
            let cy = previous.y + dy * fraction
            let along = cx * ny - cy * nx
            guard abs(along) <= line.halfWidthMeters else { continue }
            result.append(Crossing(time: t0 + (t1 - t0) * fraction, headingDegrees: heading, offsetMeters: along))
        }
        return result
    }

    /// The samples that end a step of the drive with any of it in `range`; every one but the first without a range.
    private static func steps(of times: [Double], in range: ClosedRange<Double>?) -> Range<Int> {
        guard times.count > 1 else { return 1..<1 }
        guard let range else { return 1..<times.count }
        /// The first sample of which `isReached` is true, and of all after it; as many as there are for none.
        func first(where isReached: (Double) -> Bool) -> Int {
            var (low, high) = (0, times.count)
            while low < high {
                let middle = (low + high) / 2
                if isReached(times[middle]) { high = middle } else { low = middle + 1 }
            }
            return low
        }
        let start = max(first { $0 >= range.lowerBound }, 1)
        return start..<max(start, min(first { $0 > range.upperBound } + 1, times.count))
    }

    /// Builds laps from crossings. `ignoreFirst` crossings are skipped (warm-up passes); the
    /// segment before the first counted crossing becomes an incomplete lap 0, and the segment
    /// after the last one an incomplete final lap.
    public static func laps(from crossings: [Crossing], ignoreFirst: Int, sessionStart: Double, sessionEnd: Double)
        -> [Lap]
    {
        let counted = Array(crossings.dropFirst(max(0, ignoreFirst)))
        guard !counted.isEmpty else {
            return [Lap(number: 0, start: sessionStart, end: sessionEnd, isComplete: false)]
        }
        var laps: [Lap] = []
        if counted[0].time > sessionStart {
            laps.append(Lap(number: 0, start: sessionStart, end: counted[0].time, isComplete: false))
        }
        for index in 0..<counted.count {
            let start = counted[index].time
            let isLast = index == counted.count - 1
            let end = isLast ? sessionEnd : counted[index + 1].time
            laps.append(Lap(number: index + 1, start: start, end: end, isComplete: !isLast))
        }
        return laps
    }

    /// Laps from crossings of a session recorded in more than one stretch (#1002), each stretch a
    /// range of `recordings` in the session's seconds. No lap runs from one recording into the
    /// next: the lap being driven when a recording stopped ends there, unfinished, and the next lap
    /// begins at the first crossing of the recording after. Timed across them, the lap a stop cut
    /// short took in the time in the paddock and the out-lap, and being the longest lap of the day
    /// it made every real one a short lap.
    ///
    /// The driving before the first crossing is lap 0 in the first recording, as in any session;
    /// in a later one it is no lap, as it is none in a logger's own list. A crossing between two
    /// recordings is none: the car did not go from where one stopped to where the next began.
    public static func laps(
        from crossings: [Crossing], ignoreFirst: Int, sessionStart: Double, sessionEnd: Double,
        recordings: [ClosedRange<Double>]
    ) -> [Lap] {
        let stretches = recordings.compactMap { recording -> ClosedRange<Double>? in
            let (start, end) = (max(recording.lowerBound, sessionStart), min(recording.upperBound, sessionEnd))
            return start < end ? start...end : nil
        }
        guard stretches.count > 1 else {
            return laps(from: crossings, ignoreFirst: ignoreFirst, sessionStart: sessionStart, sessionEnd: sessionEnd)
        }
        let recorded = crossings.filter { crossing in stretches.contains { $0.contains(crossing.time) } }
        let counted = recorded.dropFirst(max(0, ignoreFirst))
        guard let first = counted.first else {
            return [Lap(number: 0, start: sessionStart, end: sessionEnd, isComplete: false)]
        }
        var laps: [Lap] = []
        if let opening = stretches.first, first.time > opening.lowerBound {
            let end = opening.contains(first.time) ? first.time : opening.upperBound
            laps.append(Lap(number: 0, start: opening.lowerBound, end: end, isComplete: false))
        }
        var number = 0
        for stretch in stretches {
            let own = counted.filter { stretch.contains($0.time) }
            for (index, crossing) in own.enumerated() {
                number += 1
                let next = index + 1 < own.count ? own[index + 1].time : nil
                laps.append(
                    Lap(number: number, start: crossing.time, end: next ?? stretch.upperBound, isComplete: next != nil))
            }
        }
        return laps
    }

    /// Convenience: detect laps on a session. `recordings` are the stretches it was recorded in,
    /// when there was more than one (`RawTable.recordings`).
    public static func detect(
        in session: TelemetrySession, line: FinishLine, ignoreFirst: Int = 0, recordings: [ClosedRange<Double>] = []
    ) -> [Lap] {
        guard let lat = session[.latitude], let lon = session[.longitude], let range = session.recordedRange
        else {
            return []
        }
        let found = crossings(latitude: lat, longitude: lon, line: line)
        return laps(
            from: found, ignoreFirst: ignoreFirst, sessionStart: range.lowerBound, sessionEnd: range.upperBound,
            recordings: recordings)
    }

    /// The position and heading at `time`, useful for "use the current position as start/finish".
    public static func finishLine(at time: Double, in session: TelemetrySession, halfWidthMeters: Double = 25)
        -> FinishLine?
    {
        let sampler = TelemetrySampler(session: session)
        let sample = sampler.sample(at: time)
        guard let lat = sample[.latitude], let lon = sample[.longitude] else { return nil }
        return FinishLine(
            latitude: lat, longitude: lon, headingDegrees: sample[.heading], halfWidthMeters: halfWidthMeters)
    }
}
