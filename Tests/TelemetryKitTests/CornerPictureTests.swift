import Foundation
import Testing

@testable import TelemetryKit

/// The road behind the lines of a corner in Coaching (#918), against roads whose edges are known.
@Suite("A corner's picture (#918)")
struct CornerPictureTests {
    struct Fixture {
        let circuit: RacingLineCircuit
        let analysis: CoachingAnalysis
        let others: [LapProfile]
        let laps: [LapProfile]

        init(
            _ circuit: RacingLineCircuit, laps count: Int = 4,
            aside: (_ lap: Int, _ station: Double) -> Double = { _, _ in 0 }
        ) throws {
            self.circuit = circuit
            let session = circuit.session(laps: count, wander: 0.3, aside: aside)
            laps = TrackModelTests.profiles(of: session)
            analysis = try #require(CoachingAnalysis.analyse(lap: session.laps[1], reference: .lap(1), in: session))
            others = Array(laps.dropFirst(2))
        }

        func road(_ edges: TrackEdges?) throws -> TrackModel {
            try #require(TrackModel.make(reference: laps[0], laps: laps, edges: edges))
        }

        func picture(corner: Int = 0, _ edges: TrackEdges?, gps: GPSQuality? = nil) throws -> CornerPicture {
            CornerPicture(
                analysis: analysis, comparison: try #require(analysis.corners.dropFirst(corner).first), others: others,
                road: try road(edges), gps: gps)
        }

        /// How far each point of `edge` is from the true edge of the road.
        func errors(_ edge: CornerPicture.Edge, corner: Int = 0) throws -> [Double] {
            let apex = try #require(
                analysis.reference.position(atDistance: analysis.corners[corner].reference.corner.apexDistance))
            let plane = TrackModel.Plane(latitude0: apex.latitude, longitude0: apex.longitude)
            return edge.points.map { point in
                let place = plane.coordinate(at: point)
                let onFixture = TrackModelTests.fixturePlane.point(
                    latitude: place.latitude, longitude: place.longitude)
                let right = circuit.offset(of: onFixture)
                return abs(right - (edge.side == .right ? circuit.halfWidth : -circuit.halfWidth))
            }
        }
    }

    static func length(_ points: [SIMD2<Double>]) -> Double {
        zip(points, points.dropFirst()).map { step in
            let step = step.1 - step.0
            return (step * step).sum().squareRoot()
        }.reduce(0, +)
    }

    @Test func bothEdgesRunBesideTheLines() throws {
        let fixture = try Fixture(.stadium())
        let picture = try fixture.picture(TrackModelTests.edges(of: fixture.circuit))
        #expect(picture.edges.map(\.side) == [.left, .right] && picture.surface.count == 1)
        #expect(picture.hasRoad && !picture.isPartUncertain && !picture.isPartOfTheRoadUnknown)
        for edge in picture.edges {
            #expect(try fixture.errors(edge).allSatisfy { $0 < 0.4 })
            // As far as the lines go: round a bend one edge is longer and the other shorter.
            #expect(abs(Self.length(edge.points) - Self.length(picture.lap)) < 30)
        }
        // The lines are inside the box the picture is drawn in, and the road is too.
        let bounds = try #require(picture.bounds)
        #expect(
            (picture.edges.flatMap(\.points) + picture.lap).allSatisfy {
                all($0 .>= bounds.low) && all($0 .<= bounds.high)
            })
    }

    /// No road, and the rest as it would be with one.
    @Test func withNoEdgesThereAreOnlyTheLines() throws {
        let fixture = try Fixture(.stadium())
        let with = try fixture.picture(TrackModelTests.edges(of: fixture.circuit))
        let comparison = try #require(fixture.analysis.corners.first)
        let bare = CornerPicture(analysis: fixture.analysis, comparison: comparison, others: fixture.others)
        #expect(try fixture.picture(nil) == bare, "an estimated road is not drawn")
        #expect(!bare.hasRoad && bare.surface.isEmpty && bare.room.isEmpty && !bare.isPartOfTheRoadUnknown)
        #expect(bare.reference == with.reference && bare.lap == with.lap && bare.others == with.others)
        #expect(bare.marks == with.marks && bare.others.count == 2 && bare.reference.count > 100)
        #expect(bare.marks.contains { $0.kind == .slowest && $0.isReference })
    }

    @Test func aGapOnOneSideIsNotDrawn() throws {
        let fixture = try Fixture(.stadium())
        // From inside the first bend on, past the end of the picture: 200 to 388 m is the bend.
        let picture = try fixture.picture(TrackModelTests.edges(of: fixture.circuit, without: 280...560))
        let whole = try fixture.picture(TrackModelTests.edges(of: fixture.circuit))
        let left = picture.edges.filter { $0.side == .left }
        #expect(
            left.count == 1 && picture.edges.filter { $0.side == .right } == whole.edges.filter { $0.side == .right })
        #expect(try fixture.errors(left[0]).allSatisfy { $0 < 0.4 })
        #expect(Self.length(left[0].points) < Self.length(whole.edges[0].points) * 0.7)
        #expect(picture.isPartOfTheRoadUnknown)
        // No fill where there is nothing to fill to.
        #expect(picture.surface.count == 1 && picture.surface[0].count == 2 * left[0].points.count)
    }

    @Test func anUncertainStretchIsAPieceOfItsOwn() throws {
        let fixture = try Fixture(.stadium())
        var edges = TrackModelTests.edges(of: fixture.circuit)
        let every = fixture.circuit.length / Double(edges.right.count)
        edges.uncertain = [.init(side: .right, first: Int(250 / every), last: Int(300 / every))]
        let picture = try fixture.picture(edges)
        let right = picture.edges.filter { $0.side == .right }
        #expect(right.map(\.isUncertain) == [false, true, false] && picture.isPartUncertain)
        #expect(right[0].points.last == right[1].points.first && right[1].points.last == right[2].points.first)
        // 50 m of the road's middle, on the inside of the bend.
        #expect((35...56).contains(Self.length(right[1].points)))
        #expect(picture.edges.filter { $0.side == .left }.count == 1 && picture.surface.count == 1)
    }

    /// Between two standings the edge has no hole, and one place by itself is no piece.
    @Test func piecesShareThePlaceBetweenThem() {
        let pieces = CornerPicture.pieces([.known, .known, .uncertain, .known, .estimated, .known, .estimated])
        #expect(pieces.map(\.places) == [0...1, 1...3] && pieces.map(\.standing) == [.known, .uncertain])
        #expect(CornerPicture.pieces([.known]).isEmpty && CornerPicture.pieces([]).isEmpty)
    }

    /// The first bend begins 40 m after the start/finish line and the last ends 40 m before it: the road goes as
    /// far as the lines, which stop at the line, and not on into the other end of the lap.
    @Test func besideTheStartTheRoadStopsWhereTheLinesDo() throws {
        let circuit = RacingLineCircuit(
            [.straight(40), .bend(180, radius: 60), .straight(80), .bend(180, radius: 60), .straight(40)])
        let fixture = try Fixture(circuit)
        #expect(try fixture.analysis.corners.count == 2 && fixture.road(nil).isClosed)
        for corner in 0..<2 {
            let picture = try fixture.picture(corner: corner, TrackModelTests.edges(of: circuit))
            #expect(picture.edges.count == 2 && !picture.isPartOfTheRoadUnknown)
            let atTheLine = try #require(corner == 0 ? picture.lap.first : picture.lap.last)
            for edge in picture.edges {
                #expect(try fixture.errors(edge, corner: corner).allSatisfy { $0 < 0.5 })
                #expect(abs(Self.length(edge.points) - Self.length(picture.lap)) < 30)
                let end = try #require(corner == 0 ? edge.points.first : edge.points.last)
                #expect(Self.length([atTheLine, end]) < 13, "beside where the line begins or ends")
            }
        }
    }

    /// Round the join of a closed lap a place is found on either side of it, by a distance that goes on.
    @Test func aPlaceIsFoundAcrossTheJoin() throws {
        let road = try Fixture(.stadium()).road(nil)
        let second = road.samples[1].point
        let ahead = try #require(road.nearest(to: second, around: road.lengthMeters - 8, within: 40))
        #expect(abs(ahead.distance - road.lengthMeters - road.stepMeters) < 0.1 && abs(ahead.lateral) < 0.1)
        let behind = try #require(road.nearest(to: road.samples[road.samples.count - 1].point, around: 6, within: 40))
        #expect(abs(behind.distance + road.stepMeters) < 0.1)
        #expect(road.sample(atDistance: ahead.distance).position == road.sample(atDistance: road.stepMeters).position)
    }

    /// From one place to another: the road stops with the course and does not lead back to its start.
    @Test func anOpenCourseHasAnEndToItsRoad() throws {
        let circuit = RacingLineCircuit([.straight(300), .bend(90, radius: 50), .straight(60)])
        // The fixture leads each lap back to the start; a run ends before that.
        let whole = circuit.session(laps: 1)
        let end = (whole[.latitude]?.times.dropLast(3).last ?? 0)
        let session = TelemetrySession(
            info: whole.info, channels: Array(whole.channels.values),
            laps: [Lap(number: 1, start: 0, end: end, isComplete: true)])
        let run = try #require(TrackModelTests.profiles(of: session).first)
        let road = try #require(
            TrackModel.make(reference: run, laps: [run], edges: TrackModelTests.edges(of: circuit)))
        #expect(!road.isClosed)
        #expect(road.nearest(to: road.samples[0].point, around: -400, within: 40) == nil)
        let last = road.samples.count - 1
        let beyond = try #require(
            road.nearest(to: road.samples[last].point, around: road.lengthMeters + 20, within: 60))
        #expect(beyond.distance <= Double(last) * road.stepMeters)
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: run, in: session, reference: run, referencePhrase: "itself", sameSession: true,
                units: CoachingUnits(speed: .kilometersPerHour, distance: .meters)))
        let picture = CornerPicture(
            analysis: analysis, comparison: try #require(analysis.corners.first), road: road)
        #expect(picture.edges.count == 2)
        #expect(picture.edges.allSatisfy { abs(Self.length($0.points) - Self.length(picture.lap)) < 25 })
    }

    /// Two laps that ran wide together take Replay's road out with them, and the picture's edge stays where it
    /// was measured, with the line across it.
    @Test func lapsBeyondAnEdgeTogetherCrossIt() throws {
        // On the straight after the first bend, where the line is 1.4 m from the left edge: 2 m beyond it.
        let fixture = try Fixture(
            .stadium(), aside: { lap, station in (0...1).contains(lap) && (395...425).contains(station) ? -3.4 : 0 })
        let edges = TrackModelTests.edges(of: .stadium())
        let picture = try fixture.picture(edges)
        let left = picture.edges.filter { $0.side == .left }
        #expect(left.count == 1 && !picture.isPartOfTheRoadUnknown)
        #expect(try fixture.errors(left[0]).allSatisfy { $0 < 0.4 })
        // The nearest the line comes to the edge, and how far past it: within a step of the line's own points.
        let beyond =
            zip(left[0].points, left[0].points.dropFirst()).flatMap { a, b in
                picture.lap.compactMap { point -> Double? in
                    let (along, away) = (b - a, point - a)
                    let length = (along * along).sum().squareRoot()
                    let part = (away * along).sum() / length
                    guard length > 0, (0...length).contains(part) else { return nil }
                    let across = (along.y * away.x - along.x * away.y) / length
                    return abs(across) < 10 ? -across : nil
                }
            }.max() ?? 0
        #expect((1.5...2.5).contains(beyond), "\(beyond)")
        // Replay's road is out under both laps, and says where the edge is all the same.
        let sample = try fixture.road(edges).sample(atDistance: 410)
        #expect(sample.leftWidth - (sample.leftEdge?.metres ?? 0) > 1.5, "\(sample)")
        #expect((sample.leftEdge?.metres ?? 0) < -1)
    }

    /// The road is found by the lap's own distances, so the leg beside it is not taken for it; and
    /// where its bends are too tight for the road, which is held in, the edge stays where it was measured.
    @Test func roadBesideTheCornerIsNotTakenForIt() throws {
        let circuit = TrackModelTests.switchback()
        let fixture = try Fixture(circuit)
        let road = try fixture.road(TrackModelTests.edges(of: circuit, spacing: 2))
        #expect(road.samples.contains { $0.rightWidth < ($0.rightEdge?.metres ?? 0) - 1 })
        for corner in fixture.analysis.corners.indices {
            let picture = try fixture.picture(corner: corner, TrackModelTests.edges(of: circuit, spacing: 2))
            for edge in picture.edges {
                // Between two of the road's samples, 30° apart round a bend of 7.5 m; and never 9 m, on the next
                // leg's edge.
                let worst = try fixture.errors(edge, corner: corner).max() ?? 9
                #expect(worst < 0.9, "corner \(corner): \(worst)")
                let longest = zip(edge.points, edge.points.dropFirst()).map { Self.length([$0, $1]) }.max() ?? 0
                #expect(longest < 5, "corner \(corner): \(longest)")
            }
            #expect(picture.edges.contains { $0.side == .left } && picture.edges.contains { $0.side == .right })
        }
    }

    // MARK: - What is said

    static let metric = CoachingNotes.Formatter(units: CoachingUnits(speed: .kilometersPerHour, distance: .meters))
    static let imperial = CoachingNotes.Formatter(units: CoachingUnits(speed: .milesPerHour, distance: .feet))

    @Test func roomIsSaidOnlyBeyondTheError() throws {
        let edges = TrackModelTests.edges(of: .stadium())
        // On the line: 1.4 m from the inside edge at the apex and from the outside one at the exit.
        #expect(try Fixture(.stadium()).picture(edges).room.isEmpty)
        // 5 m wide of the apex, at 294 m.
        let fixture = try Fixture(
            .stadium(), aside: { lap, station in lap == 1 ? -5 * exp(-pow((station - 294) / 40, 2)) : 0 })
        let picture = try fixture.picture(edges)
        let apex = try #require(picture.room.first)
        #expect(apex.place == .apex && abs(apex.metres - 6.4) < 1, "\(picture.room)")
        #expect(picture.spokenRoad(edges, format: Self.metric).contains("from the inside edge at the apex"))
        // Not from an edge that is not sure.
        var doubted = edges
        doubted.uncertain = [.init(side: .right, first: 0, last: edges.right.count - 1)]
        #expect(try fixture.picture(doubted).room.contains { $0.place == .apex } == false)
    }

    @Test func theWordsSayWhereTheEdgesComeFromAndHowFarToTrustThem() throws {
        let fixture = try Fixture(.stadium())
        var edges = TrackModelTests.edges(of: fixture.circuit)
        edges.source = .init(kind: .aerialPhoto, detail: "USGS NAIP, 2022")
        let picture = try fixture.picture(edges)
        #expect(
            picture.roadCaption(edges, format: Self.metric)
                == "The road's edges are measured from an aerial photo; a line can sit 1 m to 3 m off against them.")
        #expect(picture.roadCaption(edges, format: Self.imperial)?.contains("3 ft to 10 ft off") == true)
        #expect(picture.help(edges, format: Self.metric).contains("1 m to 3 m from the true ground"))
        #expect(
            picture.spokenRoad(edges, format: Self.metric)
                == "The road's edges are drawn behind them, measured from an aerial photo.")
        edges.uncertain = [.init(side: .left, first: 60, last: 75)]
        edges.adjustedByHand = true
        let doubted = try #require(try fixture.picture(edges).roadCaption(edges, format: Self.metric))
        #expect(doubted.contains("photo and adjusted by hand;"))
        #expect(doubted.hasSuffix(" Dashed where Track Edges… has one still to check."))
        let gap = TrackModelTests.edges(of: fixture.circuit, without: 280...560)
        let part = try #require(try fixture.picture(gap).roadCaption(gap, format: Self.metric))
        #expect(part.contains("drawn by hand") && part.hasSuffix(" None is drawn where it is not known."))
        // With none, as it always was.
        let bare = try fixture.picture(nil)
        #expect(
            bare.roadCaption(edges, format: Self.metric) == nil && bare.spokenRoad(edges, format: Self.metric).isEmpty)
        #expect(bare.help(edges, format: Self.metric).hasSuffix("read the lines relative to each other."))
    }
}
