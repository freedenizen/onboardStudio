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
        let (runs, lost) = entry.runs(of: now, was: was)
        #expect(runs.map(\.number) == [1, 2, 3] && runs.map(\.cones) == [0, 2, 0])
        #expect(runs.map(\.offCourse) == [false, false, true] && lost == RunPenalties())
        // What was said of a lap is not said of a run.
        #expect(entry.runs(of: now, was: nil).runs.allSatisfy { $0.cones == 0 && !$0.offCourse })
    }

    /// Where a run is two now, the cones are on the one that has most of it, once.
    @Test func conesAreNotGivenTwice() {
        var entry = RunPenaltyTests.entry()
        entry.laps[0].cones = 2
        let runs = entry.runs(of: session([90...105, 106...150]), was: session([100...150])).runs
        #expect(runs.map(\.cones) == [0, 2])
    }

    /// What was given to a run that is gone is counted, and said.
    @Test func whatGoesWithARunIsSaid() {
        var entry = RunPenaltyTests.entry()
        (entry.laps[0].cones, entry.laps[1].cones, entry.laps[1].offCourse) = (1, 2, true)
        #expect(entry.penalties == RunPenalties(cones: 3, offCourse: 1))
        let lost = entry.runs(of: session([100...150]), was: session([100...150, 200...251])).lost
        #expect(lost == RunPenalties(cones: 2, offCourse: 1))
        #expect(lost.wordsOnceLost == "2 cones and 1 DNF you gave would be lost.")
        #expect(RunPenalties(cones: 1).wordsOnceLost == "1 cone you gave would be lost.")
        #expect(RunPenalties(offCourse: 2).wordsOnceLost == "2 DNFs you gave would be lost.")
        #expect(RunPenalties().wordsOnceLost == nil)
    }

    /// Cones and a DNF say nothing of a lap, and do not wait on the laps to come back on other runs.
    @Test func lapsHaveNoCones() {
        var entry = RunPenaltyTests.entry()
        (entry.laps[1].cones, entry.laps[2].offCourse) = (2, true)
        let drive = session([0...50, 60...111, 120...170])
        entry.readRuns(nil, of: drive, among: [])
        #expect(!entry.isRuns && entry.laps.count == 3 && entry.penalties == RunPenalties())
        #expect(entry.laps.allSatisfy { $0.cones == 0 && !$0.offCourse })
        entry.readRuns(RunCourseTests.lines, of: drive, among: [])
        #expect(entry.isRuns && entry.penalties == RunPenalties())
    }

    /// Cones typed or a course renamed while the file is read for other lines: what was read is of the session before
    /// that, and it is read again.
    @Test func whatIsSaidOfRunsMeanwhileIsNotReadOver() {
        let (base, _) = named("Spring layout")
        var (coned, renamed) = (base, base)
        coned.laps = [Record(number: 1, seconds: 52, isComplete: true, cones: 1)]
        var unconed = coned
        unconed.laps[0].cones = 0
        renamed.course?.name = "Summer layout"
        #expect(base.isRead(as: base) && !coned.isRead(as: unconed) && !renamed.isRead(as: base))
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
