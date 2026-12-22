import Foundation

@testable import TelemetryKit

/// An invented circuit whose tarmac is known, driven a few laps (#918): a loop with a hairpin, a fast side
/// and a road 12 m wide that opens to 20 m along the bottom.
struct RoadCircuit {
    /// Metres across, near enough.
    var across = 700.0
    var laps = 3
    /// How far outside the middle of the road the last lap goes along the bottom, down a pit lane.
    var pitLane: Double?
    /// Whether the car then goes half a kilometre straight out from the start/finish line.
    var paddock = false
    static let speed = 40.0
    static let plane = TrackModel.Plane(latitude0: 46, longitude0: 8)

    /// The middle of the road, `turn` of the way round, 0 to 1.
    private func middle(_ turn: Double) -> SIMD2<Double> {
        let t = 2 * .pi * turn
        let x = 0.5 * cos(t) + 0.16 * cos(2 * t) - 0.05 * sin(3 * t)
        let y = -0.36 * sin(t) + 0.13 * sin(2 * t) - 0.07 * cos(3 * t)
        return SIMD2(x, y) * across
    }

    func halfWidth(_ turn: Double) -> Double { (0.08...0.3).contains(turn) ? 10 : 6 }

    /// `right` metres right of the middle of the road.
    func point(_ turn: Double, right: Double) -> SIMD2<Double> {
        let step = 1e-4
        let along = middle(turn + step) - middle(turn - step)
        let length = (along * along).sum().squareRoot()
        return middle(turn) + SIMD2(along.y, -along.x) / length * right
    }

    /// The edges, a point every few metres. `leftMissing` leaves a part of the left one out, and `doubted` is
    /// a part of the right one the measuring was not sure of.
    func edges(leftMissing: ClosedRange<Double>? = nil, doubted: ClosedRange<Double>? = nil) -> TrackEdges {
        let turns = (0..<700).map { Double($0) / 700 }
        func place(_ turn: Double, _ side: Double) -> GeoPoint {
            let at = Self.plane.coordinate(at: point(turn, right: side * halfWidth(turn)))
            return GeoPoint(latitude: at.latitude, longitude: at.longitude)
        }
        let uncertain = doubted.map { range -> [TrackEdges.Stretch] in
            let inside = turns.indices.filter { range.contains(turns[$0]) }
            return [.init(side: .right, first: inside[0], last: inside[inside.count - 1])]
        }
        return TrackEdges(
            left: turns.filter { leftMissing?.contains($0) != true }.map { place($0, -1) },
            right: turns.map { place($0, 1) }, source: .init(kind: .drawn), uncertain: uncertain ?? [])
    }

    var session: TelemetrySession {
        let perLap = 600
        var points: [SIMD2<Double>] = []
        for lap in 0..<laps {
            for index in 0..<perLap {
                let turn = Double(index) / Double(perLap)
                var right = 3.5 * sin(6 * .pi * turn) + Double(lap) * 0.4
                if let pitLane, lap == laps - 1, (0.1...0.28).contains(turn) {
                    let away = min(1, (turn - 0.1) / 0.02, (0.28 - turn) / 0.02)
                    right += (-pitLane - right) * away * away * (3 - 2 * away)
                }
                points.append(point(turn, right: right))
            }
        }
        points.append(points[0])
        if paddock { points += (1...50).map { point(0, right: -10 * Double($0)) } }
        // Slower in lap 2, and in the bends of every lap, so that a lap gains and loses on another.
        var (distances, times) = ([0.0], [0.0])
        for index in 1..<points.count {
            let step = points[index] - points[index - 1]
            let metres = (step * step).sum().squareRoot()
            distances.append(distances[index - 1] + metres)
            times.append(times[index - 1] + metres / speed(index % perLap, of: perLap, lap: index / perLap))
        }
        let places = points.map { Self.plane.coordinate(at: $0) }
        var session = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: places.map(\.latitude)),
                Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: places.map(\.longitude)),
                Channel(role: .distance, name: "d", unit: .meters, times: times, values: distances),
                Channel(
                    role: .speed, name: "v", unit: .metersPerSecond, times: times,
                    values: times.indices.map { speed($0 % perLap, of: perLap, lap: $0 / perLap) }),
            ],
            laps: (0..<laps).map {
                Lap(number: $0 + 1, start: times[$0 * perLap], end: times[($0 + 1) * perLap], isComplete: true)
            })
        session.sectors = Sectors.analyse(mode: .equalDistance(count: 3), session: session)
        return session
    }

    private func speed(_ index: Int, of count: Int, lap: Int) -> Double {
        let turn = Double(index) / Double(count)
        // Slow enough in the pit lane that it is never the reference lap.
        if pitLane != nil, lap == laps - 1, (0.1...0.28).contains(turn) { return Self.speed / 3 }
        return Self.speed * (1 + 0.45 * cos(6 * .pi * turn)) * (lap == 1 ? 0.97 + 0.02 * sin(4 * .pi * turn) : 1)
    }
}
