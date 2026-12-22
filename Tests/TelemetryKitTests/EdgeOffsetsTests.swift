import Foundation
import Testing

@testable import TelemetryKit

/// Edges as metres either side of a lap's line, and as places in the world (#918).
@Suite("A circuit's edges beside a lap (#918)")
struct EdgeOffsetsTests {
    static func circle(_ count: Int = 100) -> EdgeLine {
        let points = (0..<count).map { index -> SIMD2<Double> in
            let angle = Double(index) / Double(count) * 2 * .pi
            let radius = Double(count) * 4 / (2 * .pi)
            return SIMD2(radius * sin(angle), radius * cos(angle))
        }
        return EdgeLine(plane: .init(latitude0: 40, longitude0: -100), points: points, step: 4)
    }

    static func offsets(_ line: EdgeLine) -> EdgeOffsets {
        let places = [EdgeOffsets.Place](repeating: .init(offset: 5, standing: .known), count: line.count)
        return EdgeOffsets(line: line, left: places, right: places)
    }

    @Test func theRightIsToTheRightOfTravel() {
        // Clockwise from the north, so the right is towards the middle.
        let line = Self.circle()
        #expect(line.isClosed)
        for index in line.points.indices {
            let inwards = -line.points[index] / (line.points[index] * line.points[index]).sum().squareRoot()
            #expect((line.rights[index] * inwards).sum() > 0.999)
        }
        #expect(line.station(0, movedBy: -1) == 99 && line.station(99, movedBy: 3) == 2)
        let open = EdgeLine(plane: line.plane, points: (0..<50).map { SIMD2(0, Double($0) * 4) }, step: 4)
        #expect(!open.isClosed && open.rights.allSatisfy { $0 == SIMD2(1, 0) })
        #expect(open.station(0, movedBy: -1) == nil && open.station(49, movedBy: 1) == nil)
    }

    @Test func runsGoRoundTheJoinOfALoopOnly() {
        let line = Self.circle(10)
        let ends: Set = [8, 9, 0, 1, 4]
        #expect(line.runs { ends.contains($0) }.map(\.first) == [4, 8])
        #expect(line.runs { ends.contains($0) }.map(\.count) == [1, 4])
        #expect(line.runs { _ in true }.map(\.count) == [10] && line.runs { _ in false }.isEmpty)
        let open = EdgeLine(plane: line.plane, points: (0..<20).map { SIMD2(0, Double($0) * 4) }, step: 4)
        #expect(open.runs { $0 < 2 || $0 > 17 }.map(\.first) == [0, 18])
    }

    @Test func whatIsOnlyEstimatedIsNotKept() throws {
        var offsets = Self.offsets(Self.circle())
        for index in 20..<60 { offsets.left[index].standing = .estimated }
        // Too short a piece to be a gap in the file, which has none under 50 m: straight across, and nobody's doubt.
        for index in 70..<75 { offsets.left[index].standing = .estimated }
        for index in [98, 99, 0] { offsets.right[index].standing = .uncertain }
        let edges = try #require(offsets.edges(source: .init(kind: .drawn)))
        #expect(edges.left.count == 55 && edges.right.count == 100)
        #expect(edges.uncertain == [.init(side: .right, first: 98, last: 0)])
        #expect(offsets.gaps(.left).map(\.first) == [20] && offsets.gaps(.right).isEmpty)
        // Nothing known of one side, and of either.
        offsets.left = offsets.left.map { .init(offset: $0.offset, standing: .estimated) }
        #expect(try #require(offsets.edges(source: .init(kind: .drawn))).left.isEmpty)
        offsets.right = offsets.left
        #expect(offsets.edges(source: .init(kind: .drawn)) == nil)
    }

    /// Kept and read along the lap again, the edges are where they were and in doubt where they were.
    @Test func edgesComeBackAsTheyWereKept() throws {
        let circuit = RacingLineCircuit.stadium()
        let session = circuit.session(laps: 4)
        let laps = session.laps.compactMap { LapProfile(lap: $0, in: session) }
        var offsets = try #require(EdgeOffsets.read(nil, reference: laps[0], laps: laps))
        #expect((offsets.left + offsets.right).allSatisfy { $0.standing == .estimated })
        let count = offsets.line.count
        for index in 0..<count {
            offsets.left[index] = .init(offset: 6 + sin(Double(index) / 9), standing: .known)
            offsets.right[index] = .init(offset: 5, standing: (30..<60).contains(index) ? .estimated : .known)
        }
        for index in [count - 2, count - 1, 0, 1, 2] { offsets.left[index].standing = .uncertain }
        let edges = try #require(offsets.edges(source: .init(kind: .aerialPhoto)))
        let read = try #require(EdgeOffsets.read(edges, reference: laps[0], laps: laps))
        #expect(zip(read.left, offsets.left).allSatisfy { abs($0.offset - $1.offset) < 0.05 })
        #expect(read.left.map(\.standing) == offsets.left.map(\.standing))
        // Where there is a gap the road's estimate stands in, but for the ends the edge itself reaches.
        let known = read.right.indices.filter { read.right[$0].standing != .estimated }
        #expect(known.allSatisfy { !(31..<59).contains($0) } && known.count >= count - 30)
        // Along another lap they are the same places.
        let other = try #require(EdgeOffsets.read(edges, reference: laps[2], laps: laps))
        for index in stride(from: 0, to: other.line.count, by: 7) {
            let place = other.line.point(.left, other.left[index].offset, at: index)
            let nearest = (0..<count).map { place - read.line.point(.left, read.left[$0].offset, at: $0) }
                .map { ($0 * $0).sum().squareRoot() }.min()
            #expect((nearest ?? 9) < 2.6)
        }
    }

    /// A doubted stretch that swings out of a lap's sight for a few places is still one stretch, or the first
    /// change to the edges would leave more to check than there was.
    @Test func aStretchIsNotReadAsTwo() throws {
        let circuit = RacingLineCircuit.stadium()
        let session = circuit.session(laps: 4)
        let laps = session.laps.compactMap { LapProfile(lap: $0, in: session) }
        var offsets = try #require(EdgeOffsets.read(nil, reference: laps[0], laps: laps))
        let away = TrackModel.Options().edgeReachMeters + 4
        for side in [TrackEdges.Side.left, .right] {
            for index in 0..<offsets.line.count { offsets[side][index] = .init(offset: 6, standing: .known) }
        }
        for index in 12..<50 { offsets.right[index].standing = .uncertain }
        offsets.right[26].offset = away
        let edges = try #require(offsets.edges(source: .init(kind: .aerialPhoto)))
        let read = try #require(EdgeOffsets.read(edges, reference: laps[0], laps: laps))
        #expect(read.right.contains { $0.standing == .known } && edges.uncertain.count == 1)
        #expect(read.line.runs { read.right[$0].standing == .uncertain }.count == 1)
        #expect(read.right.allSatisfy { $0.offset < away })
    }
}
