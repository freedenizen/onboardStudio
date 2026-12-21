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

    /// Quarter-turns are shorter than the smoothing allows for, so their apexes come out a little
    /// blunt; a ribbon about the line is 4.6 m out there.
    @Test func turnsBothWaysPutTheLineAtTheRightEdgeOfEach() throws {
        let circuit = RacingLineCircuit.bothWays()
        let track = try Self.road(circuit.session(laps: 6))
        #expect(track.corners.map(\.turnsRight) == circuit.bends.map(\.turnsRight))
        let errors = EdgeErrors(track, on: circuit)
        for bend in circuit.bends {
            let index = Self.index(at: bend.apex, on: circuit, in: track)
            let sample = track.samples[index]
            let (inside, outside) =
                bend.turnsRight ? (sample.rightWidth, sample.leftWidth) : (sample.leftWidth, sample.rightWidth)
            #expect(inside < 4 && outside > 8, "apex at \(bend.apex) m: \(inside) m inside, \(outside) m outside")
            #expect(errors.worst(at: index) < errors.symmetric[index] / 2)
        }
        #expect(errors.mean < errors.symmetricMean / 3, "\(errors.mean) against \(errors.symmetricMean)")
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
        // The detector reads the lap every 5 m, so where it puts an apex shifts by a step or two with
        // where the lap begins: under a metre of road. Read the wrong way round the lap it is 8 m.
        for distance in stride(from: 0, to: track.lengthMeters, by: 25) {
            let here = track.sample(atDistance: distance)
            let there = plain.sample(atDistance: distance + offset)
            #expect(abs(here.leftWidth - there.leftWidth) < 1, "\(distance) m: \(here.leftWidth), \(there.leftWidth)")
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
        let corridor = TrackModel.corridor(of: laps[0], laps: laps, at: distances, options: .init())
        for (sample, driven) in zip(track.samples, corridor) {
            #expect(sample.leftWidth >= -driven.left - 1e-9 && sample.rightWidth >= driven.right - 1e-9)
        }
    }

    @Test func oneTripAcrossTheRunoffIsNotRoad() throws {
        let circuit = RacingLineCircuit.stadium()
        // Off to the left, where the line is already at the edge, half way down the back straight.
        let middle = (circuit.bends[0].end + circuit.bends[1].start) / 2
        let aside = Self.bump(-15, at: middle, span: 120)
        /// The road for 160 m round there, with lap 5 going off or not.
        func road(laps: Int, goingOff: Bool) throws -> ArraySlice<TrackModel.Sample> {
            let session = circuit.session(laps: laps) { lap, station in
                goingOff && lap == 4 ? aside(station) : 0
            }
            let track = try Self.road(session)
            let index = Self.index(at: middle, on: circuit, in: track)
            return track.samples[(index - 20)...(index + 20)]
        }
        let widest = TrackModel.Options().defaultWidth + 0.5
        // Among ten laps the road there is no wider.
        let ten = try road(laps: 10, goingOff: true)
        #expect(ten.allSatisfy { $0.leftWidth + $0.rightWidth < widest })
        // Among thirty it is not moved either.
        let thirty = try road(laps: 30, goingOff: true)
        #expect(thirty.allSatisfy { $0.leftWidth + $0.rightWidth < widest })
        for (off, without) in zip(thirty, try road(laps: 30, goingOff: false)) {
            #expect(abs(off.leftWidth - without.leftWidth) < 0.3)
        }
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
