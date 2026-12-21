import Foundation

@testable import TelemetryKit

/// A road of known centre and width driven as racing lines, so where `TrackModel` puts the road's
/// edges can be checked against where they are (#917).
///
/// The road is straights and arcs. The line through a bend is the widest arc the road allows: it
/// touches the outside edge where it turns in, the inside edge at the middle of the bend and the
/// outside edge where it straightens, each less the margin a car needs. With a bend the other way far
/// off it crosses over on the straight between. With one near, it holds the inside of the first
/// bend, which is the outside of the second, until it turns in.
struct RacingLineCircuit {
    enum Piece {
        case straight(Double)
        /// Degrees turned, positive to the right, and the radius of the road's centre.
        case bend(Double, radius: Double)
    }

    /// A bend, by its places on the road's centre.
    struct Bend {
        let start: Double
        let end: Double
        /// Half the angle turned, radians.
        let halfAngle: Double
        let radius: Double
        let turnsRight: Bool
        let centre: SIMD2<Double>
        /// From the bend's centre to its apex.
        let outward: SIMD2<Double>
        var apex: Double { (start + end) / 2 }
    }

    let halfWidth: Double
    /// How far the line stays from an edge: half a car and a little.
    let margin: Double
    let bends: [Bend]
    let length: Double
    /// The road's centre every metre or so, with the way it goes.
    private let centre: [(point: SIMD2<Double>, along: SIMD2<Double>)]
    private let spacing: Double

    init(_ pieces: [Piece], halfWidth: Double = 6, margin: Double = 1.4) {
        self.halfWidth = halfWidth
        self.margin = margin
        length = pieces.reduce(0) { total, piece in
            switch piece {
            case .straight(let metres): total + metres
            case .bend(let degrees, let radius): total + abs(degrees) * .pi / 180 * radius
            }
        }
        let count = Int(length.rounded())
        spacing = length / Double(count)
        var bends: [Bend] = []
        var centre: [(point: SIMD2<Double>, along: SIMD2<Double>)] = []
        var from = SIMD2(0.0, 0.0)
        var heading = 0.0
        var travelled = 0.0
        func right(_ heading: Double) -> SIMD2<Double> { SIMD2(cos(heading), -sin(heading)) }
        func along(_ heading: Double) -> SIMD2<Double> { SIMD2(sin(heading), cos(heading)) }
        for piece in pieces {
            switch piece {
            case .straight(let metres):
                while centre.count < count, Double(centre.count) * spacing < travelled + metres {
                    let into = Double(centre.count) * spacing - travelled
                    centre.append((from + along(heading) * into, along(heading)))
                }
                from += along(heading) * metres
                travelled += metres
            case .bend(let degrees, let radius):
                let side = degrees > 0 ? 1.0 : -1.0
                let angle = abs(degrees) * .pi / 180
                let middle = from + right(heading) * side * radius
                while centre.count < count, Double(centre.count) * spacing < travelled + angle * radius {
                    let turned = heading + side * (Double(centre.count) * spacing - travelled) / radius
                    centre.append((middle - right(turned) * side * radius, along(turned)))
                }
                bends.append(
                    Bend(
                        start: travelled, end: travelled + angle * radius, halfAngle: angle / 2, radius: radius,
                        turnsRight: degrees > 0, centre: middle, outward: -right(heading + side * angle / 2) * side))
                heading += side * angle
                from = middle - right(heading) * side * radius
                travelled += angle * radius
            }
        }
        self.bends = bends
        self.centre = centre
    }

    /// Two straights and two half-turns to the right, or to the left.
    static func stadium(turningRight: Bool = true) -> RacingLineCircuit {
        let turn = turningRight ? 180.0 : -180.0
        return RacingLineCircuit(
            [.straight(200), .bend(turn, radius: 60), .straight(400), .bend(turn, radius: 60), .straight(200)])
    }

    /// Five quarter-turns to the right and one to the left, in an L, with room between them for each
    /// to be driven as if it stood alone.
    static func bothWays() -> RacingLineCircuit {
        let r = 40.0
        let right = Piece.bend(90, radius: r)
        let left = Piece.bend(-90, radius: r)
        return RacingLineCircuit([
            .straight(350 - r), right, .straight(300 - 2 * r), right, .straight(400 - 2 * r), left,
            .straight(400 - 2 * r), right, .straight(300 - 2 * r), right, .straight(700 - 2 * r), right,
            .straight(350 - r),
        ])
    }

    /// An S: a quarter-turn to the right and one to the left with `link` metres between them, on the
    /// way down a stadium. The link must be long enough to turn in on, 22 m.
    static func ess(link: Double) -> RacingLineCircuit {
        let radius = 60.0
        return RacingLineCircuit([
            .straight(200), .bend(180, radius: 2 * radius + link / 2), .straight(150), .bend(90, radius: radius),
            .straight(link), .bend(-90, radius: radius), .straight(320), .bend(180, radius: radius),
            .straight(150 + 2 * radius + 320 - 200),
        ])
    }

    // MARK: - The line

    /// The most the line leaves the road's centre by.
    private var reach: Double { halfWidth - margin }

    /// How far before a bend begins, and after it ends, the line is turning.
    func turnIn(_ bend: Bend) -> Double { 2 * reach / tan(bend.halfAngle / 2) }

    /// Whether a bend is so soon followed by one the other way that the line does not run out from it.
    private func isLinked(_ bend: Bend, to next: Bend) -> Bool {
        bend.turnsRight != next.turnsRight && next.start - bend.end < 200
    }

    /// Metres right of the road's centre the racing line is at `station` metres round it.
    func racingLine(at station: Double) -> Double {
        for (bend, next) in zip(bends, bends.dropFirst())
        where isLinked(bend, to: next) && station >= bend.apex && station <= next.apex {
            let holding = station < next.start - turnIn(next)
            return holding ? (bend.turnsRight ? reach : -reach) : arc(through: next, at: station)
        }
        for bend in bends where station >= bend.start - turnIn(bend) && station <= bend.end + turnIn(bend) {
            return arc(through: bend, at: station)
        }
        // On a straight: from the edge the last bend left it at to the one the next wants.
        let after = bends.first { $0.start > station } ?? bends[0]
        let before = bends.last { $0.end < station } ?? bends[bends.count - 1]
        let from = before.turnsRight ? -reach : reach
        let to = after.turnsRight ? -reach : reach
        let begin = before.end + turnIn(before)
        let fraction = (station - begin) / max(after.start - turnIn(after) - begin, 1)
        return from == to ? from : from + (to - from) * (1 - cos(.pi * min(max(fraction, 0), 1))) / 2
    }

    /// Where the widest arc through a bend crosses the road at `station`.
    private func arc(through bend: Bend, at station: Double) -> Double {
        let road = road(at: station)
        let right = SIMD2(road.along.y, -road.along.x)
        let outside = bend.turnsRight ? -right : right
        // Tangent to the outside on both straights, touching the inside at the apex.
        let radius = bend.radius + reach * (1 + cos(bend.halfAngle)) / (1 - cos(bend.halfAngle))
        let from = road.point - (bend.centre - bend.outward * (radius - bend.radius + reach))
        let b = from.x * outside.x + from.y * outside.y
        let c = from.x * from.x + from.y * from.y - radius * radius
        let out = -b + max(0, b * b - c).squareRoot()
        return bend.turnsRight ? -out : out
    }

    /// `laps` laps at 30 m/s, the first exactly on the racing line and the rest within `wander`
    /// metres of it. `aside` moves a lap further, metres to the right at a distance round the road.
    func session(laps: Int, wander: Double = 0.5, aside: (_ lap: Int, _ station: Double) -> Double = { _, _ in 0 })
        -> TelemetrySession
    {
        let perLap = Int((length / 2).rounded())
        var points: [SIMD2<Double>] = []
        for lap in 0..<laps {
            for index in 0..<perLap {
                let station = Double(index) * length / Double(perLap)
                let scatter = lap == 0 ? 0 : wander * sin(2 * .pi * Double(lap % 5 + 2) * station / length)
                points.append(point(at: station, right: racingLine(at: station) + scatter + aside(lap, station)))
            }
        }
        points.append(points[0])
        var distances = [0.0]
        for index in 1..<points.count {
            let step = points[index] - points[index - 1]
            distances.append(distances[index - 1] + (step.x * step.x + step.y * step.y).squareRoot())
        }
        let times = distances.map { $0 / 30 }
        let plane = TrackModel.Plane(latitude0: 37.5, longitude0: -122)
        let places = points.map { plane.coordinate(at: $0) }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: places.map(\.latitude)),
                Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: places.map(\.longitude)),
                Channel(role: .distance, name: "d", unit: .meters, times: times, values: distances),
            ],
            laps: (0..<laps).map {
                Lap(number: $0 + 1, start: times[$0 * perLap], end: times[($0 + 1) * perLap], isComplete: true)
            })
    }

    // MARK: - The road

    private func road(at station: Double) -> (point: SIMD2<Double>, along: SIMD2<Double>) {
        let place = station / spacing
        let index = Int(place.rounded(.down))
        let here = centre[(index % centre.count + centre.count) % centre.count]
        return (here.point + here.along * (place - Double(index)) * spacing, here.along)
    }

    /// The point `right` metres right of the road's centre, on the fixture's own plane.
    func point(at station: Double, right: Double) -> SIMD2<Double> {
        let road = road(at: station)
        return road.point + SIMD2(road.along.y, -road.along.x) * right
    }

    /// Metres right of the road's centre a point is, from the nearest piece of it.
    func offset(of point: SIMD2<Double>) -> Double {
        var best = (squared: Double.infinity, right: 0.0)
        for road in centre {
            let delta = point - road.point
            let squared = delta.x * delta.x + delta.y * delta.y
            if squared < best.squared { best = (squared, delta.x * road.along.y - delta.y * road.along.x) }
        }
        return best.right
    }
}
