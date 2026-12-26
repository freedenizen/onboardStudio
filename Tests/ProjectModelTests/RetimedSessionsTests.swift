import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: a step of Undo that timed several sessions again, taken back and put forward, with the driver's own edits
/// made while it went on.
@Suite("Sessions timed again in one step of Undo (#934)")
struct RetimedSessionsTests {
    typealias Reach = CircuitRetimingTests

    static func retimed(_ entry: LogbookEntry, seconds: Double) -> LogbookEntry {
        var entry = entry
        entry.laps = [.init(number: 1, seconds: seconds, isComplete: true)]
        (entry.bestLap, entry.bestLapNumber) = (seconds, 1)
        entry.lapTiming = .circuit(Reach.new)
        entry.forgetCoachedLaps()
        return entry
    }

    @Test func whatWasReadGoesBackAndWhatWasWrittenSinceStays() throws {
        var before = Reach.entry(.circuit(Reach.old))
        (before.bestLap, before.bestLapNumber) = (90, 2)
        before.coaching = CoachingSettings(dataInputID: InputID(UUID()), lap: 1)
        before.coaching?.lap = 2
        let after = Self.retimed(before, seconds: 88)
        try #require(after.coaching?.lap == nil)
        var step = RetimedSessions()
        step.note(before, after)
        #expect(step.bestsChanged == 1 && step.ids == [before.id])
        var now = after
        now.notes = "Windy"
        let back = try #require(step.takingBack(now))
        #expect(back.laps == before.laps && back.bestLap == 90 && back.lapTiming == before.lapTiming)
        #expect(back.notes == "Windy" && back.coaching?.lap == 2)
        let forward = try #require(step.reversed.takingBack(back))
        #expect(forward == now)
        // Another lap coached since is the driver's.
        now.coaching?.lap = 1
        #expect(step.takingBack(now)?.coaching?.lap == 1)
        // Timed yet another way since, it is not this step's any more.
        now = after
        now.lapTiming = .own(Reach.clubs)
        #expect(step.takingBack(now)?.laps == nil || step.takingBack(now)?.lapTiming == .own(Reach.clubs))
        #expect(step.takingBack(Reach.entry(.file())) == nil)
    }

    /// Split another way since the line was moved: its laps still go back, with their sectors from before. A step that
    /// only split it leaves it, as it is not split that way any more; and other laps than its own it never touches.
    @Test func lapsGoBackWhateverTheySplitIntoSince() throws {
        let before = Reach.entry(.circuit(Reach.old, sectors: SectorSpec()))
        var after = Self.retimed(before, seconds: 88)
        after.lapTiming?.sectors = SectorSpec()
        var line = RetimedSessions()
        line.note(before, after)
        var now = after
        now.lapTiming?.sectors = Reach.gates
        #expect(now.hasSameLaps(as: .init(after)) && !now.isTimed(as: .init(after)))
        #expect(line.takingBack(now)?.lapTiming == before.lapTiming && line.takingBack(now)?.laps == before.laps)
        var sectors = RetimedSessions()
        sectors.note(after, now)
        #expect(sectors.takingBack(now)?.lapTiming == after.lapTiming)
        now.lapTiming?.sectors = SectorSpec(mode: .equalDistance, count: 5)
        #expect(sectors.takingBack(now) == nil)
        now.lapTiming = .own(Reach.clubs, sectors: Reach.gates)
        #expect(line.takingBack(now)?.lapTiming == nil && sectors.takingBack(now)?.lapTiming == nil)
    }

    /// Lap 2 is the same lap, however it is split.
    @Test func theLapCoachedOnStaysThroughOtherSectors() {
        var entry = Reach.entry(.circuit(Reach.old, sectors: SectorSpec()))
        entry.coaching = CoachingSettings(dataInputID: InputID(UUID()), lap: 2)
        var read = entry
        read.lapTiming?.sectors = Reach.gates
        #expect(entry.takingLaps(from: read).coaching?.lap == 2)
        read.lapTiming = .circuit(Reach.new, sectors: SectorSpec())
        #expect(entry.takingLaps(from: read).coaching?.lap == nil)
    }

    /// Written twice in the step — its reference forgotten, then timed itself — it goes back to what it was first.
    @Test func oneWrittenTwiceGoesBackToTheFirst() throws {
        var first = Reach.entry(.circuit(Reach.old))
        first.coaching = CoachingSettings(dataInputID: InputID(UUID()), lap: 1)
        first.coaching?.lap = 3
        var second = first
        second.coaching?.lap = nil
        var step = RetimedSessions()
        step.note(first, second)
        #expect(step.bestsChanged == 0)
        // That alone leaves its figures as they are now, read again since or not.
        var now = second
        now.topSpeed = 61
        #expect(step.takingBack(now)?.topSpeed == 61 && step.takingBack(now)?.coaching?.lap == 3)
        let third = Self.retimed(second, seconds: 80)
        var more = RetimedSessions()
        more.note(second, third)
        step.add(more)
        #expect(step.takingBack(third) == first)
    }

    /// Notes written before the circuit's sessions were timed again, and taken back while they still are: only the
    /// notes go. Whole, the entry would have had the laps of the line before, unsaid.
    @Test func undoOfAnotherEditLeavesTheLapsReadSince() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "retimed-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let plain = Reach.entry(.circuit(Reach.old))
        var noted = plain
        noted.notes = "Windy"
        let edit = LogbookChange(
            from: .init(entries: [plain], days: [], cars: []), to: .init(entries: [noted], days: [], cars: []))
        let now = Self.retimed(noted, seconds: 80)
        try logbook.save(now, keepingModified: true)
        try logbook.apply(edit.reversed)
        let left = try #require(logbook.entry(id: plain.id))
        #expect(left.notes.isEmpty && left.laps == now.laps && left.lapTiming == now.lapTiming && left.bestLap == 80)
        try logbook.apply(edit)
        #expect(logbook.entry(id: plain.id)?.notes == "Windy" && logbook.entry(id: plain.id)?.laps == now.laps)
        // An edit that was of the timing puts back all of it.
        let timing = LogbookChange(
            from: .init(entries: [plain], days: [], cars: []), to: .init(entries: [now], days: [], cars: []))
        try logbook.apply(timing.reversed)
        #expect(logbook.entry(id: plain.id)?.laps == plain.laps)
    }

    /// A lap left out while the circuit's sessions wait to be timed again, and that taken back once this one was: the
    /// lap was one of the laps there were, so they come back whole, by the line that timed them, and it is offered to
    /// be timed again.
    @Test func undoOfALapLeftOutGoesBackToTheLineThatTimedIt() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "retimed-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var plain = Reach.entry(.circuit(Reach.old))
        (plain.bestLap, plain.bestLapNumber) = (90, 2)
        try logbook.save(plain, keepingModified: true)
        plain = try #require(logbook.entry(id: plain.id))
        var marked = plain
        marked.lapMarks = [LapMark(time: 100, reason: .traffic)]
        let edit = LogbookChange(
            from: .init(entries: [plain], days: [], cars: []), to: .init(entries: [marked], days: [], cars: []))
        let now = Self.retimed(marked, seconds: 80)
        try logbook.save(now, keepingModified: true)
        try logbook.apply(edit.reversed)
        let left = try #require(logbook.entry(id: plain.id))
        #expect(left == plain, "marks, laps, best and what timed them, all of the same reading")
        let circuit = [Reach.definition(Reach.new)]
        #expect(TimingsBehind(in: [left], definitions: circuit).line == [plain.id])
        // Undo of the move after it has nothing of its own left there to take back.
        var step = RetimedSessions()
        step.note(marked, now)
        #expect(step.takingBack(left) == nil)
    }

    /// That the circuit's line gave it no laps goes with the step that tried it, and stays through any other Undo.
    @Test func aLineTriedInVainIsUntriedWithItsStepAlone() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "retimed-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let plain = Reach.entry(nil, laps: 0)
        var noted = plain
        noted.notes = "Windy"
        let edit = LogbookChange(
            from: .init(entries: [plain], days: [], cars: []), to: .init(entries: [noted], days: [], cars: []))
        var tried = noted
        tried.circuitLineTried = Reach.new
        try logbook.save(tried, keepingModified: true)
        #expect(logbook.entry(id: plain.id)?.circuitLineTried == Reach.new, "kept in the file")
        try logbook.apply(edit.reversed)
        let left = try #require(logbook.entry(id: plain.id))
        #expect(left.notes.isEmpty && left.circuitLineTried == Reach.new)
        var step = RetimedSessions()
        step.note(noted, tried)
        #expect(step.takingBack(left)?.circuitLineTried == nil && step.takingBack(left) != nil)
        // Nor does a window's older copy of the entry lose it.
        #expect(noted.keepingReading(of: tried).circuitLineTried == Reach.new)
    }
}
