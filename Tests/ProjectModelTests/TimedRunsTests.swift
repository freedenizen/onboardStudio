import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// What is said of a start and a finish before they are kept, and what a session in runs keeps when they move (#1021).
@Suite("Runs between other lines (#1021)")
struct TimedRunsTests {
    typealias Record = LogbookEntry.LapRecord

    @Test func whatItSays() {
        let laps = SessionTimes.laps(TimedLaps(count: 4, best: 70))
        let three = SessionTimes.runs(TimedRuns(count: 3, unfinished: [3], best: 52, bestNumber: 1))
        let four = SessionTimes.runs(TimedRuns(count: 4, unfinished: [1, 2, 4], best: 51.5, bestNumber: 3))
        #expect(three.words == "3 runs, best 0:52.00")
        #expect(laps.words(changingTo: three) == "4 laps, best 1:10.00 → 3 runs, best 0:52.00")
        #expect(SessionTimes.laps(TimedLaps()).words(changingTo: three) == "No whole laps → 3 runs, best 0:52.00")
        #expect(three.words(changingTo: four) == "3 → 4 runs, best 0:52.00 → 0:51.50")
        #expect(three.words(changingTo: three) == "3 runs, best 0:52.00 as before")
        #expect(three.words(changingTo: .runs(TimedRuns())) == "3 runs, best 0:52.00 → no runs")
        #expect(TimedRuns(count: 1, unfinished: [1]).words == "1 run, none finished")
        #expect(TimedRuns(count: 4, unfinished: [1, 2, 4]).unfinishedWords == "Runs 1, 2 and 4 are DNFs.")
        #expect(TimedRuns(count: 2).unfinishedWords == nil)
    }

    /// The best is the one the Logbook calls so, cones and off-courses with it.
    @Test func theBestIsTheOneThatCounts() {
        var entry = RunPenaltyTests.entry()
        entry.laps[0].cones = 1
        entry.laps[1].offCourse = true
        entry.applyPenalties()
        #expect(
            SessionTimes(of: entry)
                == .runs(TimedRuns(count: 3, unfinished: [2, 3], finished: 2, best: entry.bestLap, bestNumber: 1)))
    }

    private static let empty = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [])

    private func session(_ runs: [ClosedRange<Double>]) -> TelemetrySession {
        var session = Self.empty
        session.laps = runs.enumerated().map {
            Lap(number: $0 + 1, start: $1.lowerBound, end: $1.upperBound, isComplete: true, kind: .run)
        }
        return session
    }

    /// The start moved to where the first run crosses it too: what was run 1 is run 2 now, and the cones were hit in that.
    @Test func aRunKeepsItsConesWhateverItsNumberIs() {
        var entry = RunPenaltyTests.entry()
        entry.laps[0].cones = 2
        entry.laps[1].offCourse = true
        let (was, now) = (session([100...150, 200...251]), session([10...60, 102...150, 201...251]))
        let runs = entry.runs(of: now, was: was)
        #expect(runs.map(\.number) == [1, 2, 3] && runs.map(\.cones) == [0, 2, 0])
        #expect(runs.map(\.offCourse) == [false, false, true])
        // What was said of a lap is not said of a run.
        #expect(entry.runs(of: now, was: nil).allSatisfy { $0.cones == 0 && !$0.offCourse })
    }

    // MARK: - The course

    private func named(_ name: String) -> (entry: LogbookEntry, tag: CourseTag) {
        let tag = CourseTag(name: name)
        return (RunCourseTests.entry(lines: RunCourseTests.lines, path: [], course: tag), tag)
    }

    /// Put right by metres or by more, it is still the course the driver named; not where others are on it, whose
    /// lines are where they were.
    @Test func aCourseOfOneSessionStaysItsCourse() {
        var (entry, tag) = named("Spring layout")
        let moved = RunLines(start: RunCourseTests.line(0, 0), finish: RunCourseTests.line(160, 100))
        let other = RunCourseTests.entry(lines: RunCourseTests.lines, path: [], course: tag)
        var shared = entry
        entry.readRuns(moved, of: Self.empty, among: [entry])
        #expect(entry.course == tag && entry.runLines == moved)
        shared.readRuns(moved, of: Self.empty, among: [shared, other])
        #expect(shared.course != nil && shared.course?.id != tag.id)
    }

    // MARK: - Written and edited

    /// The laps of a reading come with the lines they are between, and an edit from a window that had the session as it
    /// was does not put those back. Between the same lines a run's cones are the edit's.
    @Test func theLinesGoWithTheRuns() {
        var (read, _) = named("Spring layout")
        read.laps = [Record(number: 1, seconds: 52, isComplete: true, cones: 1)]
        var before = read
        (before.runLines, before.course, before.coursePath) = (nil, nil, [])
        before.laps = [Record(number: 1, seconds: 70, isComplete: true)]
        let taken = before.takingLaps(from: read)
        #expect(taken.runLines == read.runLines && taken.course == read.course && taken.laps.map(\.cones) == [1])
        #expect(taken.bestLap == 54)
        #expect(read.takingLaps(from: before).runLines == nil && read.takingLaps(from: before).course == nil)

        before.notes = "Windy"
        let edited = before.keepingReading(of: taken)
        #expect(edited.runLines == read.runLines && edited.notes == "Windy")
        var coned = taken
        coned.laps[0].cones = 3
        #expect(coned.keepingReading(of: taken).laps[0].cones == 3)
    }
}
