import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Replay's lap list marks each session's best lap and the best of them all (#844), as the
/// Logbook decides a best lap.
@Suite("Best laps marked in a list of sessions")
struct BestLapMarksTests {
    @Test func eachSessionsBestIsMarkedAndTheQuickestIsTheBestOfAll() {
        let marks = BestLapMarks(sessions: [
            .init(id: "a", bestLapNumber: 3, laps: [1: 92.0, 2: 90.5, 3: 89.9]),
            .init(id: "b", bestLapNumber: 2, laps: [1: 91.0, 2: 88.7]),
        ])
        #expect(marks.mark(session: "a", lap: 3) == .sessionBest)
        #expect(marks.mark(session: "b", lap: 2) == .bestOfAll)
        #expect(marks.mark(session: "a", lap: 1) == nil)
        #expect(marks.mark(session: "b", lap: 1) == nil)
        #expect(marks.bestOfAll == .init(session: "b", lap: 2))
    }

    @Test func oneSessionHasItsBestAndNoBestOfAll() {
        let marks = BestLapMarks(sessions: [.init(id: "a", bestLapNumber: 2, laps: [1: 92.0, 2: 90.5])])
        #expect(marks.mark(session: "a", lap: 2) == .sessionBest)
        #expect(marks.bestOfAll == nil)
    }

    /// A best lap that is not on offer marks nothing, and is not the best of all either.
    @Test func aBestThatIsNotOnOfferMarksNothing() {
        let marks = BestLapMarks(sessions: [
            .init(id: "a", bestLapNumber: 5, laps: [1: 80.0]),
            .init(id: "b", bestLapNumber: nil, laps: [1: 79.0]),
            .init(id: "c", bestLapNumber: 1, laps: [1: 85.0]),
        ])
        #expect(marks.mark(session: "a", lap: 1) == nil)
        #expect(marks.mark(session: "b", lap: 1) == nil)
        #expect(marks.mark(session: "c", lap: 1) == .sessionBest)
        #expect(marks.bestOfAll == nil)
    }

    /// The session's quickest lap left out (#554): the next quickest that counts is its best, as
    /// in the Logbook, and a quick lap left out is never the best of them all.
    @Test func aQuickestLapLeftOutIsNeverTheBest() throws {
        let (entry, session) = try LapMarksLogbookTests.entry()
        let quickest = try #require(BestLapMarks.bestLapNumber(of: session, lapMarks: []))
        #expect(quickest == entry.bestLapNumber)
        let lap = try #require(session.laps.first { $0.number == quickest })
        let leftOut = [LapMark(lap: lap, reason: .traffic)]
        let best = try #require(BestLapMarks.bestLapNumber(of: session, lapMarks: leftOut))
        #expect(best != quickest)
        // The same lap the Logbook calls the best once it is left out there.
        var marked = entry
        marked.markLap(quickest, as: .traffic, in: session)
        #expect(best == marked.bestLapNumber)

        let times = Dictionary(
            uniqueKeysWithValues: session.laps.filter(\.isComplete).compactMap { lap in
                lap.duration.map { (lap.number, $0) }
            })
        let marks = BestLapMarks(sessions: [
            .init(id: "home", bestLapNumber: best, laps: times),
            .init(id: "other", bestLapNumber: 1, laps: [1: (times[best] ?? 0) + 5]),
        ])
        #expect(marks.mark(session: "home", lap: quickest) == nil)
        #expect(marks.mark(session: "home", lap: best) == .bestOfAll)
        #expect(marks.mark(session: "other", lap: 1) == .sessionBest)
    }

    /// An out-lap and an in-lap are partial: never a session's best, however short.
    @Test func aPartialLapIsNeverTheBest() {
        let session = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"), channels: [],
            laps: [
                Lap(number: 0, start: 0, end: 20, isComplete: false),
                Lap(number: 1, start: 20, end: 110, isComplete: true),
                Lap(number: 2, start: 110, end: 198, isComplete: true),
                Lap(number: 3, start: 198, end: 230, isComplete: false),
            ])
        #expect(BestLapMarks.bestLapNumber(of: session, lapMarks: []) == 2)
    }

    /// Compare Laps starts on the best lap against the next best that counts (#845): never the
    /// partial out or in lap, never a lap left out.
    @Test func theComparisonIsTheBestAgainstTheNextBestThatCounts() {
        let session = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"), channels: [],
            laps: [
                Lap(number: 0, start: 0, end: 20, isComplete: false),
                Lap(number: 1, start: 20, end: 110, isComplete: true),
                Lap(number: 2, start: 110, end: 198, isComplete: true),
                Lap(number: 3, start: 198, end: 285, isComplete: true),
                Lap(number: 4, start: 285, end: 300, isComplete: false),
            ])
        func pair(_ marks: [LapMark]) -> [Int]? {
            BestLapMarks.comparison(in: session, lapMarks: marks).map { [$0.lap, $0.compared] }
        }
        #expect(pair([]) == [3, 2])
        let leftOut = [LapMark(lap: session.laps[2], reason: .flag)]
        #expect(pair(leftOut) == [3, 1])
        let both = leftOut + [LapMark(lap: session.laps[3], reason: .traffic)]
        #expect(pair(both) == nil)
    }
}
