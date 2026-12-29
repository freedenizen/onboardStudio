import Foundation
import Testing

@testable import TelemetryKit

/// #936: what is drawn of a channel while a logger's file is placed by hand, and how well it agrees there.
@Suite("A channel drawn against another file's (#936)")
struct ChannelTraceTests {
    static func channel(_ times: [Double], _ value: (Double) -> Double, role: ChannelRole = .rpm) -> Channel {
        Channel(role: role, name: "revs", unit: .rpm, times: times, values: times.map(value))
    }

    static func session(_ channel: Channel) -> TelemetrySession {
        TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [channel])
    }

    @Test func closeUpEveryReadingIsDrawnAndOneBeyondEachEdge() {
        let channel = Self.channel((0...10).map(Double.init)) { $0 * 100 }
        let trace = ChannelTrace(channel, offset: 100, over: 103.5...106.5, columns: 50)
        #expect(trace.points.map(\.time) == [103, 104, 105, 106, 107])
        #expect(trace.points.first == .init(time: 103, height: 0.3))
    }

    @Test func overALongDriveNoPeakIsLost() throws {
        let times = (0..<60_000).map { Double($0) / 20 }
        let channel = Self.channel(times) {
            $0 == 1_234.5 ? 9_000 : ($0 == 2_000 ? 0 : 3_000 + $0.truncatingRemainder(dividingBy: 7))
        }
        let trace = ChannelTrace(channel, over: 0...3_000, columns: 300)
        #expect(trace.points.count <= 2 * 302)
        #expect(
            trace.points.contains(.init(time: 1_234.5, height: 1))
                && trace.points.contains(.init(time: 2_000, height: 0)))
        #expect(trace.points == trace.points.sorted { $0.time < $1.time })
        #expect(try #require(trace.points.last).time > 2_990)
    }

    @Test func whereTheChannelIsNotNothingIsDrawn() {
        let channel = Self.channel((0...10).map(Double.init)) { $0 }
        #expect(ChannelTrace(channel, offset: 50, over: 0...40, columns: 10).points.isEmpty)
        #expect(ChannelTrace(channel, offset: -50, over: 0...40, columns: 10).points.isEmpty)
        #expect(ChannelTrace(channel, over: 5...5, columns: 10).points.isEmpty)
        // One that never changes is a line across the middle.
        let flat = ChannelTrace(Self.channel([0, 1, 2]) { _ in 7 }, over: 0...2, columns: 10)
        #expect(flat.points.map(\.height) == [0.5, 0.5, 0.5])
    }

    @Test func theAgreementIsThatOfWhereItLies() throws {
        func revs(_ time: Double) -> Double { 4_000 + 1_500 * sin(time / 3) + 700 * sin(time / 1.3) }
        let own = Self.session(Self.channel((0...900).map { Double($0) / 10 }, revs))
        let other = Self.session(Self.channel((0...1_000).map { Double($0) / 20 }) { revs($0 + 20) / 60 })
        func at(_ offset: Double) throws -> DataAlignment.Agreement {
            try #require(DataAlignment.agreement(of: other, with: own, by: .rpm, offset: offset))
        }
        let right = try at(20)
        #expect(abs(right.overlap - 50) < 0.001 && (right.score ?? 0) > 0.999)
        #expect(try (at(23).score ?? 1) < 0.8)
        // Too little to say, none at all, and a channel one of them lacks.
        #expect(try at(75) == .init(overlap: 15, score: nil))
        #expect(try at(500) == .init(overlap: 0, score: nil))
        #expect(DataAlignment.agreement(of: other, with: own, by: .speed, offset: 20) == nil)
    }
}
