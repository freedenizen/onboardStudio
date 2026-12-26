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
}
