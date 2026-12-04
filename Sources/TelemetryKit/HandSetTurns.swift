import Foundation

/// A circuit's turns as the driver set them by hand (#794).
///
/// Corner detection reads each lap's curvature, so it misses a fast kink a circuit still numbers
/// and puts the apex of a long bend wherever the lap's curvature peaks. Once a driver has added a
/// turn or moved one in Name Turns…, the configuration's list of turns is what its laps are
/// measured by: each turn is found on every lap where the lap passes it, with an entry, apex and
/// exit, and measured like any corner — apex speed, time through it, brake point. Nothing the
/// lap's curvature says adds a turn or takes one away.
public enum HandSetTurns {
    /// How far an added turn reaches either side of its apex when nothing else bounds it, metres.
    public static let defaultReachMeters = 40.0

    /// The turns of `turns` on the lap `path` drove, in driving order. A turn the lap does not pass
    /// within `CornerNaming.matchRadiusMeters` of — another configuration's, a lap cut short — is
    /// not on it.
    public static func corners(_ turns: [TurnName], along path: CornerDetector.Path) -> [Corner] {
        turns.compactMap { corner(for: $0, on: path) }.sorted { $0.apexDistance < $1.apexDistance }
    }

    /// `turn` on the lap `path` drove: its apex at the point of the path nearest the turn's, its
    /// entry and exit as far either side as the turn reaches. `nil` when the lap does not pass it.
    ///
    /// Where the lap passes the apex twice — a straight beside the bend, a crossover — the pass
    /// whose entry and exit also lie on the turn's is the one, so a turn is never put on the
    /// stretch of track beside it.
    public static func corner(for turn: TurnName, on path: CornerDetector.Path) -> Corner? {
        let reach = reach(of: turn)
        let before = Int((reach.before / path.step).rounded())
        let after = Int((reach.after / path.step).rounded())
        let entryPoint = turn.trace.first
        let exitPoint = turn.trace.last
        struct Pass {
            let apex: Int
            let entry: Int
            let exit: Int
            let score: Double
        }
        // Each pass of the lap within reach of the apex, at its point nearest the apex: a pass is a
        // run of points within reach, so a lap that passes twice has two.
        var passes: [[Int]] = []
        for index in 0..<path.count
        where metres(path, index, turn.latitude, turn.longitude) <= CornerNaming.matchRadiusMeters {
            if let last = passes.last?.last, last == index - 1 {
                passes[passes.count - 1].append(index)
            } else {
                passes.append([index])
            }
        }
        // Where the apex sits is where the driver put it; the entry and exit only tell the passes
        // apart.
        let candidates = passes.compactMap { pass -> Pass? in
            guard
                let apex = pass.min(by: {
                    metres(path, $0, turn.latitude, turn.longitude) < metres(path, $1, turn.latitude, turn.longitude)
                })
            else { return nil }
            let entry = path.offset(apex, by: -before) ?? 0
            let exit = path.offset(apex, by: after) ?? path.count - 1
            var score = metres(path, apex, turn.latitude, turn.longitude)
            if let entryPoint { score += metres(path, entry, entryPoint.latitude, entryPoint.longitude) }
            if let exitPoint { score += metres(path, exit, exitPoint.latitude, exitPoint.longitude) }
            return Pass(apex: apex, entry: entry, exit: exit, score: score)
        }
        let best = candidates.min { $0.score < $1.score }
        guard let best else { return nil }
        let indices = path.walk(from: best.entry, to: best.exit)
        let bearings = zip(indices, indices.dropFirst()).map { path.bearing(from: $0, to: $1) }
        let change = zip(bearings, bearings.dropFirst()).reduce(0.0) {
            $0 + CornerDetector.signedDifference($1.1, $1.0)
        }
        return Corner(
            startDistance: path.distances[best.entry], endDistance: path.distances[best.exit],
            apexDistance: path.distances[best.apex], headingChangeDegrees: change,
            lapLengthMeters: path.length, apexLatitude: path.latitude[best.apex],
            apexLongitude: path.longitude[best.apex], trace: path.trace(indices))
    }

    /// A turn set by hand at the point `apex` of `path`, reaching `before` metres back along the
    /// lap and `after` metres on: what Name Turns… keeps for a turn the driver added or moved.
    public static func turn(
        label: String, apex: Int, before: Double, after: Double, on path: CornerDetector.Path
    ) -> TurnName {
        let apex = min(max(apex, 0), path.count - 1)
        let entry = path.offset(apex, by: -Int((before / path.step).rounded())) ?? 0
        let exit = path.offset(apex, by: Int((after / path.step).rounded())) ?? path.count - 1
        return TurnName(
            label: label, latitude: path.latitude[apex], longitude: path.longitude[apex],
            trace: path.trace(path.walk(from: entry, to: exit)))
    }

    /// How far `turn` reaches back from its apex to its entry and on to its exit, metres, along
    /// its own trace; `defaultReachMeters` either way for a turn with no trace.
    public static func reach(of turn: TurnName) -> (before: Double, after: Double) {
        guard turn.trace.count >= 2 else { return (defaultReachMeters, defaultReachMeters) }
        let apex =
            turn.trace.indices.min { a, b in
                DerivedChannels.distance(
                    lat1: turn.trace[a].latitude, lon1: turn.trace[a].longitude, lat2: turn.latitude,
                    lon2: turn.longitude)
                    < DerivedChannels.distance(
                        lat1: turn.trace[b].latitude, lon1: turn.trace[b].longitude, lat2: turn.latitude,
                        lon2: turn.longitude)
            } ?? 0
        func length(_ range: Range<Int>) -> Double {
            range.dropLast().reduce(0) { total, index in
                total
                    + DerivedChannels.distance(
                        lat1: turn.trace[index].latitude, lon1: turn.trace[index].longitude,
                        lat2: turn.trace[index + 1].latitude, lon2: turn.trace[index + 1].longitude)
            }
        }
        return (length(0..<(apex + 1)), length(apex..<turn.trace.count))
    }

    private static func metres(_ path: CornerDetector.Path, _ index: Int, _ latitude: Double, _ longitude: Double)
        -> Double
    {
        DerivedChannels.distance(
            lat1: path.latitude[index], lon1: path.longitude[index], lat2: latitude, lon2: longitude)
    }
}

extension CornerDetector.Path {
    /// The index `steps` points on from `index` — back for a negative count — round the line on a
    /// closed lap; `nil` past either end of an open one, which a turn there stops at.
    public func offset(_ index: Int, by steps: Int) -> Int? {
        let target = index + steps
        if (0..<count).contains(target) { return target }
        guard isClosed else { return nil }
        // The last point of a closed lap is the first again, so the loop has `count - 1` points.
        let loop = count - 1
        return ((target % loop) + loop) % loop
    }

    /// The point of the path nearest `point`.
    public func nearestIndex(to point: GeoPoint) -> Int? {
        nearest(latitude: point.latitude, longitude: point.longitude, around: nil)?.index
    }

    /// The indices from `start` to `end` in driving order, round the line when `end` comes first —
    /// without the closing point of a closed lap, which is its first point again.
    func walk(from start: Int, to end: Int) -> [Int] {
        guard start > end else { return Array(start...end) }
        return Array(start..<(isClosed ? count - 1 : count)) + Array(0...end)
    }

    /// The bearing from one point of the path to another, degrees.
    func bearing(from a: Int, to b: Int) -> Double {
        DerivedChannels.bearing(lat1: latitude[a], lon1: longitude[a], lat2: latitude[b], lon2: longitude[b])
    }

    /// `indices` on the ground, a point every `CornerDetector.traceSpacingMeters` and the last.
    func trace(_ indices: [Int]) -> [GeoPoint] {
        let every = max(1, Int((CornerDetector.traceSpacingMeters / step).rounded()))
        return indices.enumerated().compactMap { offset, index in
            offset % every == 0 || offset == indices.count - 1
                ? GeoPoint(latitude: latitude[index], longitude: longitude[index]) : nil
        }
    }
}
