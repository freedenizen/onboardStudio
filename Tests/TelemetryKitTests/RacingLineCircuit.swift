import Foundation

@testable import TelemetryKit

/// A road of known centre and width driven as racing lines, so where `TrackModel` puts the road's
/// edges can be checked against where they are (#917).
///
/// The road is straights and arcs. The line through a bend is the widest arc the road allows: it
/// touches the outside edge where it turns in, the inside edge at the middle of the bend and the
/// outside edge where it straightens, each less the margin a car needs. When the next bend goes the
/// other way it leaves the one arc for the other along the straight line that touches both; where the
/// two bends are too close together for such arcs they are an S, driven straight from the inside of
/// one to the inside of the other.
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

    /// Five quarter-turns to the right and one to the left, in an L.
    static func bothWays() -> RacingLineCircuit {
        let r = 40.0
        let right = Piece.bend(90, radius: r)
        let left = Piece.bend(-90, radius: r)
        return RacingLineCircuit([
            .straight(250 - r), right, .straight(300 - 2 * r), right, .straight(200 - 2 * r), left,
            .straight(400 - 2 * r), right, .straight(300 - 2 * r), right, .straight(700 - 2 * r), right,
            .straight(250 - r),
        ])
    }

    /// A right and a left of 60 degrees with `link` metres between them, on the way down a stadium.
    static func ess(link: Double = 20) -> RacingLineCircuit {
        let (radius, turn) = (60.0, Double.pi / 3)
        // How far the S takes the road sideways and along, which the last bend and straight make up.
        let sideways = 2 * radius * (1 - cos(turn)) + link * sin(turn)
        let along = 2 * radius * sin(turn) + link * cos(turn)
        return RacingLineCircuit([
            .straight(200), .bend(180, radius: 80), .straight(150), .bend(60, radius: radius), .straight(link),
            .bend(-60, radius: radius), .straight(150), .bend(180, radius: 80 - sideways / 2),
            .straight(100 + along),
        ])
    }

    // MARK: - The line

    /// Whether the line has no room to reach the outside between a bend and the one after it.
    func isLinked(_ bend: Bend, to next: Bend) -> Bool {
        bend.turnsRight != next.turnsRight && next.start - turnIn(next) < bend.end + turnIn(bend)
    }

    /// The most the line leaves the road's centre by.
    private var reach: Double { halfWidth - margin }

    /// How far before a bend begins, and after it ends, the line is turning.
    func turnIn(_ bend: Bend) -> Double { 2 * reach / tan(bend.halfAngle / 2) }

    /// Metres right of the road's centre the racing line is at `station` metres round it.
    func racingLine(at station: Double) -> Double {
        for (bend, next) in zip(bends, bends.dropFirst())
        where bend.turnsRight != next.turnsRight && station >= bend.apex && station <= next.apex {
            let linked = isLinked(bend, to: next)
            let (from, to) = linked ? (inside(of: bend), inside(of: next)) : (widest(bend), widest(next))
            if let crossing = crossing(from: from, to: to, at: station) { return crossing }
            return offset(at: station, on: station < (bend.end + next.start) / 2 ? from : to)
        }
        for bend in bends where station >= bend.start - turnIn(bend) && station <= bend.end + turnIn(bend) {
            return offset(at: station, on: widest(bend))
        }
        // On a straight between two bends the same way: along the outside of both.
        let before = bends.last { $0.end < station } ?? bends[bends.count - 1]
        return before.turnsRight ? -reach : reach
    }

    private struct Arc {
        let centre: SIMD2<Double>
        let radius: Double
        let turnsRight: Bool
    }

    /// The widest arc through a bend.
    private func widest(_ bend: Bend) -> Arc {
        let radius = bend.radius + reach * (1 + cos(bend.halfAngle)) / (1 - cos(bend.halfAngle))
        return Arc(
            centre: bend.centre - bend.outward * (radius - bend.radius + reach), radius: radius,
            turnsRight: bend.turnsRight)
    }

    /// The arc along the inside of a bend.
    private func inside(of bend: Bend) -> Arc {
        Arc(centre: bend.centre, radius: bend.radius - reach, turnsRight: bend.turnsRight)
    }

    /// Where an arc crosses the road at `station`, metres right of the centre.
    private func offset(at station: Double, on arc: Arc) -> Double {
        let road = road(at: station)
        let right = SIMD2(road.along.y, -road.along.x)
        let outside = arc.turnsRight ? -right : right
        let from = road.point - arc.centre
        let b = from.x * outside.x + from.y * outside.y
        let c = from.x * from.x + from.y * from.y - arc.radius * arc.radius
        let out = -b + max(0, b * b - c).squareRoot()
        return arc.turnsRight ? -out : out
    }

    /// Where the straight line touching two arcs that turn opposite ways crosses the road at
    /// `station`; `nil` off the end of it, where the line is still on one of them.
    private func crossing(from: Arc, to: Arc, at station: Double) -> Double? {
        let between = to.centre - from.centre
        let apart = (between.x * between.x + between.y * between.y).squareRoot()
        guard apart > from.radius + to.radius else { return nil }
        // Turned from the way between the centres to the first arc's radius at the touch.
        let angle = acos((from.radius + to.radius) / apart) * (from.turnsRight ? 1 : -1)
        let ahead = between / apart
        let radial = SIMD2(
            ahead.x * cos(angle) - ahead.y * sin(angle), ahead.x * sin(angle) + ahead.y * cos(angle))
        let start = from.centre + radial * from.radius
        let line = to.centre - radial * to.radius - start
        let road = road(at: station)
        let right = SIMD2(road.along.y, -road.along.x)
        let away = start - road.point
        let out = (away.x * line.y - away.y * line.x) / (right.x * line.y - right.y * line.x)
        let reached = road.point + right * out - start
        let along = (reached.x * line.x + reached.y * line.y) / (line.x * line.x + line.y * line.y)
        return (0...1).contains(along) ? out : nil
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
