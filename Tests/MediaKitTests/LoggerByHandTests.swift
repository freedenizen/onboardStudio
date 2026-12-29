import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #936: another logger's file placed by the driver. The pair is the invented one of Line Up with…, whose ECU's second
/// 0 is the logger's second 17.5; the logger's file is 90 s long and the ECU's 60 s.
@Suite("Lining a logger's file up by hand (#936)")
struct LoggerByHandTests {
    static func matching() throws -> LoggerMatching {
        func read(_ name: String) throws -> TelemetrySession {
            let files = LoggerReadingFilesTests()
            defer { try? FileManager.default.removeItem(at: files.directory) }
            return try FormatDetector.importSession(at: files.write(LoggerReadingFilesTests.fixture(name), as: name))
        }
        return LoggerMatching(session: try read("line-up-logger.csv"), logger: try read("line-up-ecu.csv"))
    }

    static func byHand(_ before: LoggerLineUp? = nil) throws -> LoggerByHand {
        LoggerByHand(try matching(), loggerName: "ecu.csv", before: before)
    }

    @Test func aFileNotLinedUpOpensAtTheStartAndIsKeptByHand() throws {
        var state = try Self.byHand()
        #expect(state.offset == 0 && state.role == .rpm)
        #expect(state.changed == LoggerLineUp(offset: 0, origin: .byHand))
        for seconds in [10, 1, 1, 1, 1, 1, 1, 1, 0.1, 0.1, 0.1, 0.1, 0.1] { state.nudge(by: seconds) }
        // No tenth of a tenth from adding up tenths.
        #expect(state.changed == LoggerLineUp(offset: 17.5, origin: .byHand))
    }

    @Test func aLineUpNotChangedStaysAsItWasReached() throws {
        let match = LoggerLineUp(offset: 17.498, origin: .match(role: "throttle", score: 0.99))
        var state = try Self.byHand(match)
        #expect(state.offset == 17.498 && state.role == .throttle && state.changed == nil)
        state.nudge(by: 1)
        #expect(state.changed == LoggerLineUp(offset: 18.498, origin: .byHand))
        state.nudge(by: -1)
        #expect(state.changed == nil)
    }

    @Test func itSaysWhereTheFileLiesAndHowWellItMatches() throws {
        var state = try Self.byHand()
        state.offset = 17.5
        #expect(state.place.hasPrefix("ecu.csv begins 17.50 s after the session and ends 12."))
        let score = try #require(state.match?.split(separator: " ").dropFirst(2).first.flatMap { Double($0) })
        #expect(score > 0.97 && state.match?.hasPrefix("RPM matches ") == true)
        state.offset = 80
        #expect(state.isWithinSession && state.match?.contains("too little to say how well it matches") == true)
        for (offset, words) in [
            (200.0, "begins after the session has ended"), (-200, "ends before the session begins"),
        ] {
            state.offset = offset
            #expect(!state.isWithinSession && state.place.contains(words))
            #expect(state.match == "The files have no RPM at the same moment here.")
        }
    }

    @Test func withNoChannelInCommonAnOffsetCanStillBeSet() throws {
        let pair = try Self.matching()
        let logger = TelemetrySession(
            info: pair.logger.info,
            channels: pair.logger.channels.values.filter { ![.rpm, .throttle].contains($0.role) }
                + [Channel(role: .oilPressure, name: "sump", unit: .none, times: [0, 60], values: [1, 2])])
        var state = LoggerByHand(
            LoggerMatching(session: pair.session, logger: logger), loggerName: "ecu.csv", before: nil)
        #expect(state.role == nil && state.traces(columns: 100) == nil && state.match == nil)
        state.offset = 17.5
        #expect(state.isWithinSession && state.changed == LoggerLineUp(offset: 17.5, origin: .byHand))
        #expect(state.place.contains("begins 17.50 s after the session"))
    }

    @Test func aStretchOfTheSessionIsDrawnAndStaysWithinIt() throws {
        var state = try Self.byHand()
        #expect(state.span == state.whole && state.stretches == [60, 10])
        state.shown = 10
        state.look(at: 0)
        #expect(state.span.lowerBound == state.whole.lowerBound && state.middle == state.whole.lowerBound + 5)
        state.look(at: 1_000)
        #expect(abs(state.span.upperBound - state.whole.upperBound) < 1e-9)
        // Wider, the same middle would reach beyond the end.
        state.shown = 60
        #expect(abs(state.span.upperBound - state.whole.upperBound) < 1e-9 && state.middles.contains(state.middle))
        state.shown = nil
        #expect(state.span == state.whole)
    }

    /// Placed right, the two lines lie over each other.
    @Test func placedRightTheTwoAreDrawnAlike() throws {
        var state = try Self.byHand()
        func apart() throws -> Double {
            let traces = try #require(state.traces(columns: 1_000))
            let near = traces.logger.points.compactMap { point in
                traces.own.points.min { abs($0.time - point.time) < abs($1.time - point.time) }
                    .map { abs($0.height - point.height) }
            }
            return near.reduce(0, +) / Double(max(near.count, 1))
        }
        let wrong = try apart()
        state.offset = 17.5
        #expect(try apart() < 0.06 && wrong > 0.15)
    }
}
