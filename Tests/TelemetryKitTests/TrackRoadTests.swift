import Foundation
import Testing

@testable import TelemetryKit

/// The road a map draws between a circuit's measured edges (#918), against roads whose edges are known.
@Suite("A track's road (#918)")
struct TrackRoadTests {
    static let plane = TrackModel.Plane(latitude0: 37.5, longitude0: -122)

    static func point(_ place: GeoPoint) -> SIMD2<Double> {
        plane.point(latitude: place.latitude, longitude: place.longitude)
    }

    static func place(_ circuit: RacingLineCircuit, _ station: Double, right: Double) -> GeoPoint {
        let at = plane.coordinate(at: circuit.point(at: station, right: right))
        return GeoPoint(latitude: at.latitude, longitude: at.longitude)
    }

    static let stadium = RacingLineCircuit.stadium()
    static let session = stadium.session(laps: 3)

    @Test func theRoadIsBetweenTheEdgesAllTheWayRound() throws {
        for circuit in [Self.stadium, .stadium(turningRight: false), .bothWays()] {
            let session = circuit.session(laps: 2)
            let road = try #require(TrackRoad(session: session, edges: TrackModelTests.edges(of: circuit)))
            #expect(road.isWhole && road.pieces.count == 1 && road.share == 1 && !road.isPartUncertain)
            for place in try #require(road.pieces.first) {
                #expect(abs(circuit.offset(of: Self.point(place.left)) + circuit.halfWidth) < 0.3)
                #expect(abs(circuit.offset(of: Self.point(place.right)) - circuit.halfWidth) < 0.3)
            }
            // It ends where it began, so that no gap is left at the start/finish line.
            #expect(road.pieces[0].first == road.pieces[0].last)
        }
    }

    /// The measured edge, where Replay's road goes out to the laps driven beyond it (#941).
    @Test func lapsDrivenBeyondAnEdgeDoNotMoveIt() throws {
        let wide = Self.stadium.session(laps: 5) { _, station in
            (300...400).contains(station) ? 3 * (1 - cos(2 * .pi * (station - 300) / 100)) : 0
        }
        let road = try #require(TrackRoad(session: wide, edges: TrackModelTests.edges(of: Self.stadium)))
        #expect(road.isWhole)
        for place in road.pieces[0] {
            #expect(abs(Self.stadium.offset(of: Self.point(place.right)) - 6) < 0.3)
        }
    }

    @Test func aStretchWithoutASideIsNoRoad() throws {
        let missing = 250.0...390
        let road = try #require(
            TrackRoad(session: Self.session, edges: TrackModelTests.edges(of: Self.stadium, without: missing)))
        #expect(!road.isWhole && road.share < 0.95 && road.share > 0.8)
        // One piece, across the start/finish line, in the order it is driven.
        let piece = try #require(road.pieces.first)
        #expect(road.pieces.count == 1 && piece[0].distance > 380 && (piece.last?.distance ?? 0) < 260)
        #expect(Self.departures(from: road, along: 100...240) { _ in 0 }.isEmpty)
        #expect(Self.departures(from: road, along: 300...340) { _ in 0 } == [0..<21])
    }

    /// Between two of its points an edge goes on, up to the longest step; beyond that nobody knows it.
    @Test func aGapInTheFileIsAGapInTheRoad() throws {
        for (missing, isWhole) in [(500.0...530, true), (500...560, false)] {
            let edges = TrackModelTests.edges(of: Self.stadium, spacing: 2, without: missing)
            let road = try #require(TrackRoad(session: Self.session, edges: edges))
            #expect(road.isWhole == isWhole)
        }
    }

    /// Where a perpendicular or two passed between an edge's points the road goes on, and no further.
    @Test func aFewPlacesWithoutAnEdgeAreFilled() {
        let sure = TrackRoad.Sides(left: 6, right: 4, isUncertain: false)
        let doubted = TrackRoad.Sides(left: 8, right: 4, isUncertain: true)
        let few = TrackRoad.bridged([sure, nil, nil, nil, doubted], isClosed: true)
        #expect(
            few.map { $0?.left } == [6, 6.5, 7, 7.5, 8]
                && few.map { $0?.isUncertain } == [false, true, true, true, true])
        let many = [sure] + [TrackRoad.Sides?](repeating: nil, count: 10) + [doubted]
        #expect(TrackRoad.bridged(many, isClosed: true) == many)
        // Across the start of a circuit, and not between the two ends of a hill climb.
        let ends: [TrackRoad.Sides?] = [nil, sure, sure, nil]
        #expect(TrackRoad.bridged(ends, isClosed: true) == [sure, sure, sure, sure])
        #expect(TrackRoad.bridged(ends, isClosed: false) == ends)
        #expect(TrackRoad.bridged([nil, nil], isClosed: true) == [nil, nil])
    }

    @Test func anUncertainStretchIsRoadThatSaysSo() throws {
        var edges = TrackModelTests.edges(of: Self.stadium)
        let sure = try #require(TrackRoad(session: Self.session, edges: edges))
        edges.uncertain = [.init(side: .right, first: 100, last: 120)]
        let road = try #require(TrackRoad(session: Self.session, edges: edges))
        #expect(road.isWhole && road.isPartUncertain && !sure.isPartUncertain)
        #expect(road.pieces.map { $0.map(\.left) } == sure.pieces.map { $0.map(\.left) })
        #expect(road.pieces.map { $0.map(\.right) } == sure.pieces.map { $0.map(\.right) })
    }

    @Test func thereIsNoneWithoutALapOrBesideAnotherCircuit() {
        let edges = TrackModelTests.edges(of: Self.stadium)
        var lapless = Self.session
        lapless.laps = []
        #expect(TrackRoad(session: lapless, edges: edges) == nil)
        let elsewhere = (0..<20).map { GeoPoint(latitude: -30 + Double($0) * 1e-4, longitude: 100) }
        let other = TrackEdges(left: elsewhere, right: elsewhere, source: .init(kind: .drawn))
        #expect(TrackRoad(session: Self.session, edges: other) == nil)
        let oneSided = TrackEdges(left: edges.left, right: [], source: .init(kind: .drawn))
        #expect(TrackRoad(session: Self.session, edges: oneSided) == nil)
    }

    @Test func thePlacesAreInTheLapsOwnTime() throws {
        let road = try #require(TrackRoad(session: Self.session, edges: TrackModelTests.edges(of: Self.stadium)))
        let lap = try #require(Sectors.referenceLap(in: Self.session))
        let end = try #require(lap.end)
        for place in road.pieces[0] {
            #expect(place.time >= lap.start && place.time <= end)
            #expect(abs((place.time - lap.start) * 30 - place.distance) < 1, "30 m/s")
        }
    }
}

// MARK: - Leaving the road

extension TrackRoadTests {
    /// Where a car driven along `stations`, a place every 2 m, `right` metres right of the middle of the
    /// stadium's 12 m, is not on `road`.
    static func departures(
        from road: TrackRoad, along stations: ClosedRange<Double>, right: (Double) -> Double
    ) -> [Range<Int>] {
        road.departures(
            of: stride(from: stations.lowerBound, through: stations.upperBound, by: 2).map {
                place(stadium, $0, right: right($0))
            })
    }

    static func road() throws -> TrackRoad {
        try #require(TrackRoad(session: session, edges: TrackModelTests.edges(of: stadium)))
    }

    /// `metres` right between `stations`, with 40 m to get there and to come back.
    static func aside(_ metres: Double, _ stations: ClosedRange<Double>) -> (Double) -> Double {
        { station in
            let away = min(1, (station - stations.lowerBound) / 40, (stations.upperBound - station) / 40)
            return metres * max(0, away)
        }
    }

    /// From the last place between the edges to the first one back, however far out it goes.
    @Test func thePitLaneRunsOntoTheRoadAtBothEnds() throws {
        for lane in [25.0, 60, -25] {
            let right = Self.aside(lane, 20...300)
            let runs = Self.departures(from: try Self.road(), along: 0...320, right: right)
            let run = try #require(runs.first)
            let offsets = (0...160).map { abs(right(Double($0) * 2)) }
            #expect(runs.count == 1)
            #expect(offsets[run.lowerBound] <= 6.3 && offsets[run.lowerBound + 1] > 5.7, "the edge is 6 m out")
            #expect(offsets[run.upperBound - 1] <= 6.3 && offsets[run.upperBound - 2] > 5.7)
        }
    }

    /// 4 m beyond the edge all the way: a wall is all there is between.
    @Test func thePitLaneBehindAWallIsNotTheRoad() throws {
        for lane in [10.0, -10] {
            let runs = Self.departures(from: try Self.road(), along: 0...320, right: Self.aside(lane, 20...300))
            #expect(runs.count == 1 && (runs.first?.count ?? 0) > 110)
        }
    }

    @Test func aCarThatRanWideIsOnTheRoad() throws {
        let road = try Self.road()
        #expect(Self.departures(from: road, along: 0...320) { _ in 5 }.isEmpty)
        #expect(Self.departures(from: road, along: 0...320, right: Self.aside(13, 100...220)).isEmpty, "7 m off")
        #expect(Self.departures(from: road, along: 0...320) { _ in 8.5 }.isEmpty, "the GPS's error, all the way")
        #expect(!Self.departures(from: road, along: 0...320, right: Self.aside(20, 100...200)).isEmpty, "gone")
    }

    /// Hundreds of metres from any piece of the road, which begins with edges.
    @Test func farFromTheLapIsNotTheRoad() throws {
        for metres in [100.0, 300, 900, 5_000] {
            #expect(Self.departures(from: try Self.road(), along: 0...40) { _ in metres } == [0..<21])
        }
        #expect(Self.departures(from: try Self.road(), along: 0...40) { _ in -900 } == [0..<21])
        #expect(try Self.road().departures(of: []).isEmpty)
    }
}
