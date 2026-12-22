import Foundation
import Testing

@testable import TelemetryKit

/// Where the road's edges are, against a road of known edges driven as racing lines (#917).
extension TrackModelTests {
    /// How far the model's edges are from the road's, and how far those of a ribbon of equal width
    /// either side of the same line would be; metres, one entry per sample.
    struct EdgeErrors {
        var left: [Double] = []
        var right: [Double] = []
        var symmetric: [Double] = []

        /// The worse of the two edges at a sample.
        func worst(at index: Int) -> Double { max(left[index], right[index]) }
        var mean: Double { zip(left, right).map { ($0 + $1) / 2 }.reduce(0, +) / Double(left.count) }
        var symmetricMean: Double { symmetric.reduce(0, +) / Double(symmetric.count) }

        init(_ track: TrackModel, on circuit: RacingLineCircuit) {
            let half = circuit.halfWidth
            for sample in track.samples {
                let coordinate = track.plane.coordinate(at: sample.point)
                let point = fixturePlane.point(latitude: coordinate.latitude, longitude: coordinate.longitude)
                let heading = sample.heading * .pi / 180
                func error(_ right: Double, edge: Double) -> Double {
                    abs(circuit.offset(of: point + SIMD2(cos(heading), -sin(heading)) * right) - edge)
                }
                left.append(error(-sample.leftWidth, edge: -half))
                right.append(error(sample.rightWidth, edge: half))
                symmetric.append((error(-half, edge: -half) + error(half, edge: half)) / 2)
            }
        }
    }

    static let fixturePlane = TrackModel.Plane(latitude0: 37.5, longitude0: -122)

    static func profiles(of session: TelemetrySession) -> [LapProfile] {
        session.laps.compactMap { LapProfile(lap: $0, in: session) }
    }

    /// The road along the first lap of `session`, measured by all of them.
    static func road(_ session: TelemetrySession, options: TrackModel.Options = .init()) throws -> TrackModel {
        let laps = profiles(of: session)
        let reference = try #require(laps.first)
        return try #require(TrackModel.make(reference: reference, laps: laps, options: options))
    }

    /// The sample nearest the racing line at `station` metres round the road.
    static func index(at station: Double, on circuit: RacingLineCircuit, in track: TrackModel) -> Int {
        let point = circuit.point(at: station, right: circuit.racingLine(at: station))
        let coordinate = fixturePlane.coordinate(at: point)
        let found = track.nearest(
            to: track.plane.point(latitude: coordinate.latitude, longitude: coordinate.longitude))
        return Int((found.distance / track.stepMeters).rounded()) % track.samples.count
    }

    /// A smooth step aside and back, `metres` at `middle`, over `span` metres of road.
    static func bump(_ metres: Double, at middle: Double, span: Double) -> (Double) -> Double {
        { station in
            let from = abs(station - middle) / (span / 2)
            return from < 1 ? metres * (1 + cos(.pi * from)) / 2 : 0
        }
    }

    // MARK: - Racing lines on a road of known edges

    @Test(arguments: [true, false])
    func racingLinesFindTheRoadsEdges(turningRight: Bool) throws {
        let circuit = RacingLineCircuit.stadium(turningRight: turningRight)
        let track = try Self.road(circuit.session(laps: 6))
        #expect(track.corners.count == 2)
        let errors = EdgeErrors(track, on: circuit)
        for bend in circuit.bends {
            for (place, station) in [("entry", bend.start), ("apex", bend.apex), ("exit", bend.end)] {
                let worst = errors.worst(at: Self.index(at: station, on: circuit, in: track))
                #expect(worst < 1.5, "\(place) at \(station) m is \(worst) m out")
            }
        }
        #expect(errors.mean < errors.symmetricMean / 3, "\(errors.mean) against \(errors.symmetricMean)")
    }

    @Test func turnsBothWaysPutTheLineAtTheRightEdgeOfEach() throws {
        let circuit = RacingLineCircuit.bothWays()
        let track = try Self.road(circuit.session(laps: 6))
        #expect(track.corners.map(\.turnsRight) == circuit.bends.map(\.turnsRight))
        // Each bend is driven as if it stood alone, and the detector must see them so.
        for (corner, next) in zip(track.corners, track.corners.dropFirst())
        where corner.turnsRight != next.turnsRight {
            #expect(next.startDistance - corner.endDistance >= TrackModel.Options().linkedCornerFarMeters)
        }
        let errors = EdgeErrors(track, on: circuit)
        for bend in circuit.bends {
            for (place, station) in [("entry", bend.start), ("apex", bend.apex), ("exit", bend.end)] {
                let worst = errors.worst(at: Self.index(at: station, on: circuit, in: track))
                #expect(worst < 1.5, "\(place) at \(station) m is \(worst) m out")
            }
        }
        #expect(errors.mean < errors.symmetricMean / 3, "\(errors.mean) against \(errors.symmetricMean)")
    }

    // MARK: - Corners one after the other, opposite ways

    @Test(arguments: [25.0, 40, 60, 100, 150])
    func bothCornersOfAnSAreFound(link: Double) throws {
        let circuit = RacingLineCircuit.ess(link: link)
        let lap = try #require(Self.profiles(of: circuit.session(laps: 1)).first)
        #expect(CornerDetector.corners(of: lap).map(\.turnsRight) == [true, true, false, true])
    }

    @Test(arguments: [25.0, 40, 60])
    func anSIsHeldToOneSideUntilTheSecondBend(link: Double) throws {
        let circuit = RacingLineCircuit.ess(link: link)
        let session = circuit.session(laps: 6)
        let (first, second) = (circuit.bends[1].apex, circuit.bends[2].apex)
        /// The worst edge between the two apexes, and the fastest the road's middle moves sideways
        /// there against the line, metres a metre.
        func between(_ options: TrackModel.Options) throws -> (worst: Double, rate: Double) {
            let track = try Self.road(session, options: options)
            let errors = EdgeErrors(track, on: circuit)
            let indices =
                Self.index(at: first, on: circuit, in: track)...Self.index(at: second, on: circuit, in: track)
            let middles = track.samples[indices].map { ($0.rightWidth - $0.leftWidth) / 2 }
            let rates = zip(middles, middles.dropFirst()).map { abs($1 - $0) / track.stepMeters }
            return (indices.map { errors.worst(at: $0) }.max() ?? 0, rates.max() ?? 0)
        }
        // As fast as the true middle moves against the line there.
        let trueRates = stride(from: first, to: second - 4, by: 1).map {
            abs(circuit.racingLine(at: $0 + 4) - circuit.racingLine(at: $0)) / 4
        }
        let crossing = try #require(trueRates.max())
        let road = try between(.init())
        #expect(road.worst < 2.5, "\(road.worst) m")
        #expect(road.rate <= crossing, "\(road.rate) against \(crossing)")
        // Run out to the outside of the first on the way, the road would jump across the link.
        var runningOut = TrackModel.Options()
        runningOut.linkedCornerFarMeters = 1
        let jumping = try between(runningOut)
        #expect(jumping.rate > crossing && jumping.worst > 5)
    }

    /// The nearer the next corner the other way, the less of the road a corner's exit runs out over.
    @Test func anExitRunsOutByHowFarTheNextCornerIs() {
        func corner(_ start: Double, right: Bool) -> Corner {
            Corner(
                startDistance: start, endDistance: start + 100, apexDistance: start + 50,
                headingChangeDegrees: right ? 90 : -90, lapLengthMeters: 1_000)
        }
        func positions(_ corners: [Corner], at distances: [Double]) -> [Double] {
            TrackModel.linePositions(for: corners, at: distances, lap: 1_000, options: .init())
        }
        let links = [1.0, 40, 100, 160, 199]
        for right in [true, false] {
            /// How far from the first corner's outside edge its exit is, and the next one's entry.
            func places(link: Double, nextRight: Bool) -> [Double] {
                positions([corner(100, right: right), corner(200 + link, right: nextRight)], at: [200, 200 + link])
                    .map { right ? $0 : 1 - $0 }
            }
            let linked = links.map { places(link: $0, nextRight: !right) }
            let exits = linked.map { $0[0] }
            #expect(exits.allSatisfy { $0 > 0.15 && $0 < 0.85 }, "\(exits)")
            #expect(zip(exits, exits.dropFirst()).allSatisfy { $0 > $1 }, "\(exits)")
            #expect(abs(exits[2] - 0.5) < 1e-9, "half way to 200 m, half way across the road")
            // The next corner's outside is the side the line is already on, however near it is.
            #expect(linked.allSatisfy { abs($0[1] - 0.85) < 1e-9 })
            // Far enough off, or the same way, the corner is driven as if it stood alone.
            #expect(abs(places(link: 200, nextRight: !right)[0] - 0.15) < 1e-9)
            #expect(abs(places(link: 40, nextRight: right)[0] - 0.15) < 1e-9)
        }
        // Across the finish line, 100 m from the last corner to the first.
        let across = [corner(25, right: false), corner(825, right: true)]
        #expect(abs(positions(across, at: [925])[0] - 0.5) < 1e-9)
    }

    @Test func oneLapAloneIsPlacedByItsCorners() throws {
        let circuit = RacingLineCircuit.stadium()
        let track = try Self.road(circuit.session(laps: 1))
        let width = TrackModel.Options().defaultWidth
        #expect(track.samples.allSatisfy { abs($0.leftWidth + $0.rightWidth - width) < 0.01 })
        let apex = track.samples[Self.index(at: circuit.bends[0].apex, on: circuit, in: track)]
        #expect(apex.leftWidth > 9 && apex.rightWidth < 3, "a right-hander's apex is at its right edge")
        let entry = track.samples[Self.index(at: circuit.bends[0].start, on: circuit, in: track)]
        #expect(entry.leftWidth < 4 && entry.rightWidth > 8, "and it is entered from its left")
    }

    @Test func aCornerOnTheFinishLineIsPlacedLikeAnyOther() throws {
        let plain = try #require(TrackModel.make(reference: try Self.profile(0)))
        let offset = Self.geometry.firstBend.lowerBound + Self.geometry.bendLength / 2
        let moved = SyntheticTrack.session(laps: 2, startOffset: offset)
        let track = try #require(TrackModel.make(reference: try Self.profile(0, in: moved)))
        #expect(track.corners.contains { $0.wrapsStartFinish })
        // The detector puts the apex of a corner on the line 14 m from where it puts it elsewhere, so
        // each road is read at its own corners' places. Read the wrong way round the lap they are 8 m out.
        func widths(_ track: TrackModel, _ corner: Corner) -> [Double] {
            [corner.startDistance, corner.apexDistance, corner.endDistance].map {
                track.sample(atDistance: $0).leftWidth
            }
        }
        let onTheLine = try #require(track.corners.first { $0.wrapsStartFinish })
        for (here, there) in zip(widths(track, onTheLine), widths(plain, plain.corners[0])) {
            #expect(abs(here - there) < 0.3, "\(here) m, \(there) m")
        }
    }

    @Test func withNoCornersTheLineIsInTheMiddle() throws {
        // Bends so wide the detector calls none of it a corner.
        let circuit = RacingLineCircuit([.bend(360, radius: 300)], margin: 6)
        let track = try Self.road(circuit.session(laps: 3))
        #expect(track.corners.isEmpty)
        #expect(track.samples.allSatisfy { abs($0.leftWidth - 6) < 0.01 && abs($0.rightWidth - 6) < 0.01 })
    }

    // MARK: - What the laps say over the prior

    @Test func lapsToOneSideMoveThatEdge() throws {
        let circuit = RacingLineCircuit.stadium()
        let apex = circuit.bends[0].apex
        let aside = Self.bump(5, at: apex, span: 160)
        let session = circuit.session(laps: 6) { lap, station in lap == 0 ? 0 : aside(station) }
        let track = try Self.road(session)
        let plain = try Self.road(circuit.session(laps: 6))
        let index = Self.index(at: apex, on: circuit, in: track)
        #expect(plain.samples[index].rightWidth < 3)
        #expect(track.samples[index].rightWidth > 5 + 1.3, "the laps' 5 m and a car's half")
        #expect(track.samples[index].leftWidth < plain.samples[index].leftWidth - 2, "the road moved, not grew")

        // What was driven is on the road everywhere, the smoothing notwithstanding.
        let laps = Self.profiles(of: session)
        let distances = track.samples.indices.map { Double($0) * track.stepMeters }
        let offsets = TrackModel.offsets(of: laps, from: laps[0], at: distances, options: .init())
        let corridor = TrackModel.corridor(offsets: offsets, options: .init())
        for (sample, driven) in zip(track.samples, corridor) {
            #expect(sample.leftWidth >= -driven.left - 1e-9 && sample.rightWidth >= driven.right - 1e-9)
        }
    }

    /// The road on the back straight, where the line is by the left edge, with the laps in `off`
    /// going `metres` to the left there.
    private static func backStraight(laps: Int, off: Set<Int>, by metres: Double) throws
        -> (middle: TrackModel.Sample, around: ArraySlice<TrackModel.Sample>)
    {
        let circuit = RacingLineCircuit.stadium()
        let middle = (circuit.bends[0].end + circuit.bends[1].start) / 2
        let aside = bump(-metres, at: middle, span: 120)
        let track = try road(circuit.session(laps: laps) { lap, station in off.contains(lap) ? aside(station) : 0 })
        let index = index(at: middle, on: circuit, in: track)
        return (track.samples[index], track.samples[(index - 20)...(index + 20)])
    }

    @Test(arguments: [3, 6, 10, 30])
    func oneTripAcrossTheRunoffIsNotRoad(laps: Int) throws {
        let options = TrackModel.Options()
        let off = try Self.backStraight(laps: laps, off: [2], by: 15)
        let without = try Self.backStraight(laps: laps, off: [], by: 15)
        #expect(abs(off.middle.leftWidth - without.middle.leftWidth) < 0.3, "\(off.middle.leftWidth) m")
        #expect(off.around.allSatisfy { $0.leftWidth + $0.rightWidth < options.defaultWidth + 0.1 })
        // While it is still near the others, on the way out and back, it is one of them.
        for (here, there) in zip(off.around, without.around) {
            #expect(here.leftWidth - there.leftWidth < options.lapSupportMeters + 0.3)
        }
    }

    @Test func twoLapsWideTogetherAreRoad() throws {
        let off = try Self.backStraight(laps: 10, off: [2, 5], by: 5)
        #expect(off.middle.leftWidth > 5 + 1.3, "\(off.middle.leftWidth) m")
        // Of two laps nothing says which is the odd one.
        #expect(try Self.backStraight(laps: 2, off: [1], by: 5).middle.leftWidth > 5 + 1)
    }

    @Test func lapsSpreadWiderThanTheUsualWidthWidenTheCircuitUpToTheCap() throws {
        let circuit = RacingLineCircuit.stadium()
        let options = TrackModel.Options()
        // Half the laps run to the right of the line for 300 m round the back straight's middle.
        let middle = (circuit.bends[0].end + circuit.bends[1].start) / 2
        func road(corridor: Double) throws -> (there: Double, elsewhere: Double) {
            let metres = corridor - 2 * options.edgeMargin
            let track = try Self.road(
                circuit.session(laps: 6, wander: 0) { lap, station in
                    guard lap >= 3 else { return 0 }
                    let from = abs(station - middle)
                    return from < 100 ? metres : Self.bump(metres, at: 0, span: 100)(from - 100)
                })
            func width(_ station: Double) -> Double {
                let sample = track.samples[Self.index(at: station, on: circuit, in: track)]
                return sample.leftWidth + sample.rightWidth
            }
            return (width(middle), width(0))
        }
        let narrow = try road(corridor: 10)
        #expect(abs(narrow.there - 12) < 0.1 && abs(narrow.elsewhere - 12) < 0.1)
        // One width for the circuit, as circuits state it: it is as wide where the laps kept together.
        let wide = try road(corridor: 14)
        #expect(abs(wide.there - 14) < 0.1 && abs(wide.elsewhere - 14) < 0.1, "\(wide)")
        // The circuit's width stops at the cap; the laps' own stretch is still under all of them.
        let wider = try road(corridor: 20)
        #expect(abs(wider.there - 20) < 0.1 && abs(wider.elsewhere - options.maximumWidth) < 0.1, "\(wider)")
    }

    // MARK: - Bends too tight for the road

    @Test func onlyTheInsideOfABendIsHeldIn() throws {
        // Hairpins of 10 m on a road wide for them, with the edges left unsmoothed so that they ask
        // for all they can.
        var options = TrackModel.Options()
        options.defaultWidth = 18
        options.widthSmoothingMeters = 0
        let session = SyntheticTrack.session(radius: 10, laps: 1)
        let track = try #require(TrackModel.make(reference: try Self.profile(0, in: session), options: options))
        #expect(track.corners.count == 2 && track.corners.allSatisfy(\.turnsRight))
        var held = 0
        var widerOutside = 0
        for index in track.samples.indices {
            let sample = track.samples[index]
            let next = track.samples[(index + 1) % track.samples.count]
            let turn = CornerDetector.signedDifference(next.heading, sample.heading) * .pi / 180
            guard turn > 0.05 else { continue }
            let limit = track.stepMeters / turn * 0.8
            #expect(sample.rightWidth <= limit + 1e-9 && next.rightWidth <= limit + 1e-9)
            if abs(sample.rightWidth - limit) < 1e-9 { held += 1 }
            if sample.leftWidth > limit { widerOutside += 1 }
        }
        #expect(held > 0, "the limit was needed")
        #expect(widerOutside > 0, "and the outside is not held to it")
        #expect(track.samples.allSatisfy { $0.leftWidth >= 1 && $0.rightWidth >= 1 }, "the line is on the road")
    }
}
