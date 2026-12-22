import Foundation
import Testing

@testable import TelemetryKit

/// The road at a circuit's real edges (#918), against roads whose edges are known.
extension TrackModelTests {
    /// The true edges of `circuit`, a point every `spacing` metres of its centre, moved `outward`
    /// metres. `without` leaves out the left edge's points in a stretch of it.
    static func edges(
        of circuit: RacingLineCircuit, spacing: Double = 4, from start: Double = 0, leftOutward: Double = 0,
        rightOutward: Double = 0, without missing: ClosedRange<Double>? = nil
    ) -> TrackEdges {
        let count = Int((circuit.length / spacing).rounded(.up))
        func side(_ right: Double, skipping: ClosedRange<Double>? = nil) -> [GeoPoint] {
            (0..<count).compactMap { index in
                let station = (start + Double(index) * circuit.length / Double(count))
                    .truncatingRemainder(dividingBy: circuit.length)
                if let skipping, skipping.contains(station) { return nil }
                let place = fixturePlane.coordinate(at: circuit.point(at: station, right: right))
                return GeoPoint(latitude: place.latitude, longitude: place.longitude)
            }
        }
        return TrackEdges(
            left: side(-circuit.halfWidth - leftOutward, skipping: missing),
            right: side(circuit.halfWidth + rightOutward), source: .init(kind: .drawn))
    }

    /// The road along the first lap of `session` with `edges`, measured by all its laps.
    static func road(_ session: TelemetrySession, edges: TrackEdges?) throws -> TrackModel {
        let laps = profiles(of: session)
        let reference = try #require(laps.first)
        return try #require(TrackModel.make(reference: reference, laps: laps, edges: edges))
    }

    /// A road that goes there, back 15 m beside itself, there again and home: 3 m from edge to edge
    /// between its legs, and the third leg 30 m from the first, going the same way.
    static func switchback() -> RacingLineCircuit {
        let r = 7.5
        return RacingLineCircuit([
            .straight(150), .bend(180, radius: r), .straight(120), .bend(-180, radius: r), .straight(160),
            .bend(180, radius: 60), .straight(400), .bend(180, radius: 75), .straight(210),
        ])
    }

    // MARK: - Where the edges are known

    @Test(arguments: ["stadium", "left stadium", "both ways", "ess", "other spacing", "other start"])
    func theRoadIsAtTheRealEdges(name: String) throws {
        let circuit: RacingLineCircuit =
            switch name {
            case "left stadium": .stadium(turningRight: false)
            case "both ways": .bothWays()
            case "ess": .ess(link: 40)
            default: .stadium()
            }
        let edges = Self.edges(
            of: circuit, spacing: name == "other spacing" ? 11 : 4, from: name == "other start" ? 317 : 0)
        let session = circuit.session(laps: 6, wander: 0.2)
        let errors = EdgeErrors(try Self.road(session, edges: edges), on: circuit)
        let worst = errors.left.indices.map { errors.worst(at: $0) }.max() ?? .infinity
        #expect(worst < 0.3, "\(name): \(worst) m")
        // What the estimate makes of the same laps, so that the test is of the edges.
        let estimated = EdgeErrors(try Self.road(session, edges: nil), on: circuit)
        #expect(estimated.mean > 2 * errors.mean)
    }

    @Test func aWideRoadIsAsWideAsItIs() throws {
        // 26 m, where the laps can make it no more than 16.
        let circuit = RacingLineCircuit(
            [.straight(200), .bend(180, radius: 60), .straight(400), .bend(180, radius: 60), .straight(200)],
            halfWidth: 13)
        let track = try Self.road(circuit.session(laps: 3, wander: 0.2), edges: Self.edges(of: circuit))
        let errors = EdgeErrors(track, on: circuit)
        #expect(errors.left.indices.allSatisfy { errors.worst(at: $0) < 0.3 })
        #expect(abs(track.samples[0].leftWidth + track.samples[0].rightWidth - 26) < 0.1)
    }

    @Test func roadBesideThisOneIsNotTakenForIt() throws {
        let circuit = Self.switchback()
        let session = circuit.session(laps: 3, wander: 0.2)
        let track = try Self.road(session, edges: Self.edges(of: circuit, spacing: 2))
        let errors = EdgeErrors(track, on: circuit)
        // The three legs, clear of where the line turns in; the nearest wrong edge is 3 m further.
        for legs in [20.0...130, 190...280, 350...440] {
            for station in stride(from: legs.lowerBound, through: legs.upperBound, by: 10) {
                let worst = errors.worst(at: Self.index(at: station, on: circuit, in: track))
                #expect(worst < 0.3, "\(station) m is \(worst) m out")
            }
        }
        // In the hairpins too, but for what the bend's limit takes: never on the next leg's edge.
        #expect(errors.left.indices.allSatisfy { errors.worst(at: $0) < 1.5 })
    }

    /// The first leg's left edge is missing, and the third leg's, going the same way, is in reach of it.
    @Test func roadBesideAMissingEdgeIsNotTakenForItEither() throws {
        let circuit = Self.switchback()
        let session = circuit.session(laps: 3, wander: 0.2)
        let whole = try Self.road(session, edges: Self.edges(of: circuit, spacing: 2))
        let track = try Self.road(session, edges: Self.edges(of: circuit, spacing: 2, without: 0...150))
        let estimate = try Self.road(session, edges: nil)
        for station in stride(from: 30.0, through: 110, by: 10) {
            let index = Self.index(at: station, on: circuit, in: track)
            #expect(abs(track.samples[index].leftWidth - estimate.samples[index].leftWidth) < 0.01, "\(station) m")
        }
        for station in stride(from: 350.0, through: 440, by: 10) {
            let index = Self.index(at: station, on: circuit, in: track)
            #expect(track.samples[index] == whole.samples[index], "\(station) m")
        }
    }

    // MARK: - Where they are not

    @Test func withoutEdgesTheRoadIsTheEstimate() throws {
        let sessions = [
            RacingLineCircuit.stadium().session(laps: 6), RacingLineCircuit.bothWays().session(laps: 2),
            RacingLineCircuit.ess(link: 40).session(laps: 1), SyntheticTrack.session(radius: 10, laps: 3),
        ]
        let elsewhere = (0..<20).map { GeoPoint(latitude: -30 + Double($0) * 1e-4, longitude: 100) }
        for session in sessions {
            let laps = Self.profiles(of: session)
            let plain = try #require(TrackModel.make(reference: laps[0], laps: laps))
            #expect(try Self.road(session, edges: nil).samples == plain.samples)
            // Edges of some other place are none here, and move nothing by a bit.
            let far = TrackEdges(left: elsewhere, right: elsewhere, source: .init(kind: .drawn))
            #expect(try Self.road(session, edges: far).samples == plain.samples)
        }
    }

    @Test(arguments: [100.0, 300, 500])
    func aMissingStretchIsEstimatedWithNoStepAtItsEnds(length: Double) throws {
        let circuit = RacingLineCircuit.stadium()
        // From the back straight on, into the second bend where it is long.
        let missing = 420.0...(420 + length)
        let session = circuit.session(laps: 6, wander: 0.2)
        let whole = try Self.road(session, edges: Self.edges(of: circuit))
        let track = try Self.road(session, edges: Self.edges(of: circuit, without: missing))
        let estimate = try Self.road(session, edges: nil)
        #expect(zip(track.samples, whole.samples).allSatisfy { $0.rightWidth == $1.rightWidth }, "that side is whole")
        // The edge and the estimate are up to `apart` metres from each other; the blend covers that in
        // 20 m, and on top of it the widths move as they do anyway.
        let apart = zip(whole.samples, estimate.samples).map { abs($0.leftWidth - $1.leftWidth) }.max() ?? 0
        func steps(_ track: TrackModel) -> Double {
            zip(track.samples, track.samples.dropFirst()).map { abs($0.leftWidth - $1.leftWidth) }.max() ?? 0
        }
        let bound = apart * track.stepMeters / 20 * 1.3 + max(steps(whole), steps(estimate))
        #expect(steps(track) < bound, "\(steps(track)) m in a step, against \(bound)")
        let reach = TrackModel.Options().widthSmoothingMeters + 2 * track.stepMeters
        for (index, sample) in track.samples.enumerated() {
            let place = track.plane.coordinate(at: sample.point)
            let point = Self.fixturePlane.point(latitude: place.latitude, longitude: place.longitude)
            let station = stride(from: 0.0, to: circuit.length, by: 2).min {
                func away(_ station: Double) -> Double {
                    let delta = circuit.point(at: station, right: 0) - point
                    return (delta * delta).sum()
                }
                return away($0) < away($1)
            }
            guard let station else { continue }
            if station > missing.lowerBound + reach, station < missing.upperBound - reach {
                #expect(abs(sample.leftWidth - estimate.samples[index].leftWidth) < 1e-9, "\(station) m")
            } else if station < missing.lowerBound - 8 || station > missing.upperBound + 8 {
                #expect(abs(sample.leftWidth - whole.samples[index].leftWidth) < 1e-9, "\(station) m")
            }
        }
    }

    @Test func theBlendJoinsWhatIsKnownWithoutAStep() {
        let estimate = [Double](repeating: 2, count: 40)
        var known = [Double?](repeating: 6, count: 40)
        #expect(TrackModel.blended(known, into: estimate, over: 5) == [Double](repeating: 6, count: 40))
        known[10] = nil
        #expect(abs(TrackModel.blended(known, into: estimate, over: 5)[10] - 5.2) < 1e-9, "one sample out is near both")
        // A gap across the loop's seam.
        for index in [35, 36, 37, 38, 39, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9] { known[index] = nil }
        let road = TrackModel.blended(known, into: estimate, over: 5)
        #expect(road[2] == 2 && road[34] == 6 && road[11] == 6)
        #expect(zip(road, road.dropFirst() + road.prefix(1)).allSatisfy { abs($0 - $1) < 1.2 }, "\(road)")
        #expect(TrackModel.blended([nil, nil], into: [1, 2], over: 5) == [1, 2])
        #expect(TrackModel.blended([4, nil, nil], into: [1, 1, 1], over: 0) == [4, 1, 1], "and no blend is none")
    }

    // MARK: - What was driven beyond them

    /// Metres each side of the road is wider at each sample, and the sample the laps left at.
    struct Widening {
        var left: [Double]
        var right: [Double]
        var at: Int
    }

    /// Laps in `off` going 6 m to the left of the others in the middle of the back straight, where the
    /// line is 1.4 m from the left edge: the road there less the road with every lap on the line.
    private static func widened(off: Set<Int>, of laps: Int) throws -> Widening {
        let circuit = RacingLineCircuit.stadium()
        let middle = (circuit.bends[0].end + circuit.bends[1].start) / 2
        let aside = bump(-6, at: middle, span: 120)
        let edges = edges(of: circuit)
        let plain = try road(circuit.session(laps: laps, wander: 0.2), edges: edges)
        let track = try road(
            circuit.session(laps: laps, wander: 0.2) { lap, station in off.contains(lap) ? aside(station) : 0 },
            edges: edges)
        return Widening(
            left: zip(track.samples, plain.samples).map { $0.leftWidth - $1.leftWidth },
            right: zip(track.samples, plain.samples).map { $0.rightWidth - $1.rightWidth },
            at: index(at: middle, on: circuit, in: track)
        )
    }

    @Test func lapsTogetherBeyondAnEdgeWidenTheRoadThereOnly() throws {
        let road = try Self.widened(off: [2, 4], of: 6)
        #expect(abs(road.left[road.at] - 6) < 0.4, "\(road.left[road.at]) m")
        #expect(road.left.allSatisfy { $0 > -0.3 })
        #expect(road.right.allSatisfy { abs($0) < 0.3 }, "the other edge stays")
        let around = (road.at - 16)...(road.at + 16)
        #expect(road.left.indices.allSatisfy { around.contains($0) || road.left[$0] < 0.3 })
    }

    @Test(arguments: [2, 3, 6])
    func oneLapBeyondAnEdgeByItselfDoesNot(laps: Int) throws {
        let road = try Self.widened(off: [1], of: laps)
        // On its way out it is one of the others for as long as it is within 2 m of them.
        #expect(road.left.allSatisfy { $0 < 2.4 }, "\(road.left.max() ?? 0) m")
        #expect(abs(road.left[road.at]) < 0.3, "\(road.left[road.at]) m")
    }

    // MARK: - A line and edges that do not agree

    @Test func aLineOutsideAnEdgeIsStillOnTheRoad() throws {
        let circuit = RacingLineCircuit.stadium()
        // The left edge comes in until the line, 1.4 m inside it on the straights, is 0.5 m outside it.
        let edges = Self.edges(of: circuit, leftOutward: -1.9)
        let track = try Self.road(circuit.session(laps: 1), edges: edges)
        let options = TrackModel.Options()
        #expect(track.samples.allSatisfy { $0.leftWidth.isFinite && $0.rightWidth.isFinite })
        #expect(track.samples.allSatisfy { min($0.leftWidth, $0.rightWidth) >= options.minimumSideWidth })
        #expect(track.samples[0].leftWidth == options.minimumSideWidth)
        #expect(abs(track.samples[0].rightWidth - 10.6) < 0.3)
    }

    @Test func aDamagedEdgeIsHeldIn() throws {
        let circuit = RacingLineCircuit.stadium()
        let session = circuit.session(laps: 3)
        let options = TrackModel.Options()
        let wide = try Self.road(session, edges: Self.edges(of: circuit, leftOutward: 29))
        #expect((wide.samples.map(\.leftWidth).max() ?? 0) == options.maximumRealSideWidth)
        // Points thrown about, in any order: a road all the same.
        var edges = Self.edges(of: circuit)
        for index in edges.left.indices {
            edges.left[index].latitude += 4e-4 * sin(Double(index * index))
            edges.left[index].longitude += 4e-4 * cos(Double(index * 7))
        }
        edges.right.sort { sin($0.latitude * 1e7) < sin($1.latitude * 1e7) }
        for sample in try Self.road(session, edges: edges).samples {
            #expect((1...options.maximumRealSideWidth).contains(sample.leftWidth))
            #expect((1...options.maximumRealSideWidth).contains(sample.rightWidth))
        }
        // The same place over and over is no edge.
        edges.left = [GeoPoint](repeating: edges.left[0], count: 50)
        edges.right = edges.left
        let plain = try Self.road(session, edges: nil)
        #expect(try Self.road(session, edges: edges).samples == plain.samples)
    }

    // MARK: - Edges that are not this lap's

    /// On the switchback a leg's edge listed the wrong way runs with the leg beside it.
    static let bothShapes = ["stadium", "switchback"]
    static func shape(_ name: String) -> RacingLineCircuit { name == "switchback" ? switchback() : .stadium() }

    @Test(arguments: bothShapes, ["reversed", "swapped and reversed", "swapped"])
    func edgesTheWrongWayRoundAreNotUsed(shape: String, wrong: String) throws {
        let circuit = Self.shape(shape)
        let session = circuit.session(laps: 3, wander: 0.2)
        var edges = Self.edges(of: circuit, spacing: 2)
        if wrong.contains("swapped") { (edges.left, edges.right) = (edges.right, edges.left) }
        if wrong.contains("reversed") {
            edges.left.reverse()
            edges.right.reverse()
        }
        let track = try Self.road(session, edges: edges)
        let estimate = try Self.road(session, edges: nil)
        let other = zip(track.samples, estimate.samples).filter { $0 != $1 }.count
        #expect(other == 0, "\(other) of \(track.samples.count) samples are not the estimate")
    }

    @Test(arguments: bothShapes)
    func oneSideTheWrongWayRoundLeavesTheOther(shape: String) throws {
        let circuit = Self.shape(shape)
        let session = circuit.session(laps: 3, wander: 0.2)
        var edges = Self.edges(of: circuit, spacing: 2)
        let whole = try Self.road(session, edges: edges)
        edges.left.reverse()
        let track = try Self.road(session, edges: edges)
        #expect(track.samples.map(\.rightWidth) == whole.samples.map(\.rightWidth))
        #expect(track.samples.map(\.leftWidth) == (try Self.road(session, edges: nil)).samples.map(\.leftWidth))
    }

    /// One leg's left edge and nothing else of that side: the first leg's, on the outside, and the
    /// second's, between it and the third.
    @Test(arguments: [15.0...135, 185...285])
    func aSideMeasuredOnOneLegOnlyIsUsedThere(leg: ClosedRange<Double>) throws {
        let circuit = Self.switchback()
        let session = circuit.session(laps: 3, wander: 0.2)
        var edges = Self.edges(of: circuit, spacing: 2)
        let whole = try Self.road(session, edges: edges)
        let spacing = circuit.length / Double(edges.left.count)
        edges.left = edges.left.indices.filter { leg.contains(Double($0) * spacing) }.map { edges.left[$0] }
        let track = try Self.road(session, edges: edges)
        for station in stride(from: leg.lowerBound + 10, through: leg.upperBound - 10, by: 10) {
            let index = Self.index(at: station, on: circuit, in: track)
            #expect(track.samples[index].leftWidth == whole.samples[index].leftWidth, "\(station) m")
        }
    }
}
