import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Undo and Redo of a circuit's line and sectors, each part of the step by itself (#934).
extension CircuitRetimerTests {
    /// The case the bar makes possible: its Undo of a line move comes after the sectors were edited. The edit stays, on
    /// the circuit and on the sessions, whose laps go back.
    @Test func sectorsEditedSinceStayWhenTheLineGoesBack() async throws {
        defer { files.forget() }
        let first = try await slowSession()
        let all = [first, try copy(of: first, named: "second")]
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, first, to: line) == nil)
        await retimer.finished()
        let moved = try all.map(now)
        #expect(await split(retimer, first, into: Self.quarters) == nil)
        await retimer.finished()
        #expect(retimer.activity?.summary.hasPrefix("2 sessions timed again.") == true, "still so, and still to undo")
        let edited = Date(timeIntervalSince1970: 1_600_000_000)
        for entry in try all.map(now) {
            var old = entry
            old.modified = edited
            try logbook.save(old, keepingModified: true)
        }
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        #expect(kept(first) == first.lapTiming?.line && keptSectors(first) == Self.quarters)
        #expect(retimer.activity?.canUndo == false && retimer.activity?.isReading == true)
        retimer.undoShown()
        await retimer.finished()
        for entry in all {
            #expect(try laps(entry) == entry.laps.map(\.seconds) && isSplit(entry, into: Self.quarters))
            #expect(try now(entry).lapTiming?.line == entry.lapTiming?.line && now(entry).bestLap == entry.bestLap)
            #expect(try now(entry).modified == edited, "what follows from Undo is no edit")
        }
        #expect(retimer.activity == nil && offered(by: retimer).isEmpty)
        // Forward again, over the same sectors; and then those back too.
        #expect(undo.undoActionName == "Put Back Start/Finish")
        undo.undo()
        await retimer.finished()
        #expect(kept(first) == line && keptSectors(first) == Self.quarters)
        #expect(try all.allSatisfy { try isSplit($0, into: Self.quarters) && laps($0) == moved[0].laps.map(\.seconds) })
        undo.undo()
        await retimer.finished()
        #expect(kept(first) == line && keptSectors(first) == SectorSpec())
        #expect(try all.map { try now($0).lapTiming } == moved.map(\.lapTiming))
        #expect(try all.map { try now($0).laps } == moved.map(\.laps))
    }

    /// A step of both, whose line was placed elsewhere since: the sectors alone go back, and come again. The turns
    /// pinned for the line it gave stay pinned, as the line has gone past them.
    @Test func ofBothTheSectorsGoBackUnderALinePlacedSince() async throws {
        defer { files.forget() }
        let first = try await slowSession()
        let all = [first, try copy(of: first, named: "second")]
        let key = LogbookFilter.circuitKey(of: first)
        let names = [TurnName(label: "3", latitude: 1, longitude: 1)]
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        undo.beginUndoGrouping()
        let problem = await retimer.make(
            CircuitChange(
                key: key, title: "Test", line: line, sectors: Self.quarters, pinned: [.init(key: key, turns: names)]),
            timing: first.id, by: .circuit(line, sectors: Self.quarters), name: "Change", undo: undo)
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(problem == nil && retimer.activity?.summary.hasPrefix("2 sessions timed again.") == true)
        let since = try FileTimingTests.line(at: 100)
        try tracks.setTiming(line: since, id: key)
        retimer.definitionsChanged()
        #expect(retimer.activity == nil, "what was said of the line is over, though its sectors are there")
        undo.undo()
        await retimer.finished()
        #expect(kept(first) == since && keptSectors(first) == SectorSpec())
        #expect(tracks.definition(id: key)?.turnNames == names)
        undo.redo()
        await retimer.finished()
        #expect(kept(first) == since && keptSectors(first) == Self.quarters)
        // Not by the step's line, which is the circuit's no more.
        #expect(
            try all.allSatisfy { try isSplit($0, into: Self.quarters) && now($0).lapTiming?.line == $0.lapTiming?.line }
        )
        #expect(try all.allSatisfy { try laps($0) == $0.laps.map(\.seconds) })
        #expect(
            retimer.activity?.trouble
                == "The circuit's line has been placed elsewhere since, so only the sectors were redone.")
    }

    /// The line was placed elsewhere after the step was undone, as a video's Save Track Definition does: the sectors come
    /// again, and the sessions keep the laps they have, as the step's line is not the circuit's.
    @Test func ofBothTheSectorsComeAgainUnderALinePlacedSince() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let line = try FileTimingTests.line(at: 60)
        let own = try copy(of: all[0], named: "own") {
            $0.lapTiming = $0.lapTiming?.line.map { .own($0, sectors: SectorSpec()) }
            $0.coaching = CoachingSettings(dataInputID: InputID($0.id))
            $0.coaching?.reference = .logbook(entryID: all[1].id, lap: 1)
        }
        let everyone = all + [own]
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters, line: line) == nil)
        await retimer.finished()
        undo.undo()
        await retimer.finished()
        #expect(try everyone.map(now) == everyone)
        let since = try FileTimingTests.line(at: 100)
        try tracks.setTiming(line: since, id: LogbookFilter.circuitKey(of: all[0]))
        undo.redo()
        #expect(
            retimer.activity?.trouble
                == "The circuit's line has been placed elsewhere since, so only the sectors were redone.")
        #expect(retimer.activity?.canTryAgain == false)
        await retimer.finished()
        #expect(retimer.activity?.trouble?.contains("so only the sectors were redone") == true, "said till it is read")
        #expect(kept(all[0]) == since && keptSectors(all[0]) == Self.quarters)
        for entry in everyone {
            #expect(try isSplit(entry, into: Self.quarters) && laps(entry) == entry.laps.map(\.seconds))
            #expect(try now(entry).lapTiming?.line == entry.lapTiming?.line && now(entry).coaching == entry.coaching)
        }
        undo.undo()
        await retimer.finished()
        #expect(try everyone.map(now) == everyone && kept(all[0]) == since && keptSectors(all[0]) == SectorSpec())
        #expect(retimer.activity == nil)
        undo.redo()
        await retimer.finished()
        #expect(try everyone.allSatisfy { try isSplit($0, into: Self.quarters) && laps($0) == $0.laps.map(\.seconds) })
    }

    /// Of a step whose sectors alone were made again, what the bar says is of those: it stays until they are changed.
    @Test func whatIsSaidOfSectorsMadeAgainAloneIsOfThem() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let key = LogbookFilter.circuitKey(of: all[0])
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters, line: try FileTimingTests.line(at: 60)) == nil)
        await retimer.finished()
        undo.undo()
        try tracks.setTiming(line: FileTimingTests.line(at: 100), id: key)
        try FileManager.default.removeItem(atPath: all[1].file.path)
        undo.redo()
        await retimer.finished()
        retimer.dismiss()
        #expect(retimer.activity?.missing == 1 && retimer.activity?.trouble == nil)
        try tracks.setTiming(sectors: Self.halves, id: key)
        retimer.definitionsChanged()
        #expect(retimer.activity == nil)
    }

    /// What a step says is over once the same of the same circuit is changed again.
    @Test func aStepIsOverWithWhatItChanged() throws {
        defer { files.forget() }
        let line = try FileTimingTests.line(at: 60)
        func change(_ key: String, line: LapLineSpec? = nil, sectors: SectorSpec? = nil) -> CircuitChange {
            CircuitChange(key: key, title: "Test", line: line, sectors: sectors)
        }
        let moved = step(of: change("Q1", line: line, sectors: Self.halves))
        #expect(moved.isOver(with: change("Q1", line: line)))
        #expect(
            !moved.isOver(with: change("Q1", sectors: Self.quarters)) && !moved.isOver(with: change("Q2", line: line)))
        // Its sectors alone made again, what it says is of those.
        moved.isMade(.sectors)
        #expect(
            !moved.isOver(with: change("Q1", line: line)) && moved.isOver(with: change("Q1", sectors: Self.quarters)))
        let split = step(of: change("Q1", sectors: Self.halves))
        #expect(
            split.isOver(with: change("Q1", sectors: Self.quarters)) && !split.isOver(with: change("Q1", line: line)))
        // For what cannot be written.
        #expect(moved.keptWords == "line and sectors" && split.keptWords == "sectors")
        #expect(step(of: change("Q1", line: line)).keptWords == "line")
    }

    func step(of change: CircuitChange) -> CircuitTimingStep {
        CircuitTimingStep(
            name: "Change", backName: "Put Back", kept: KeptCircuit(change, in: tracks), due: [],
            activity: CircuitTimingActivity(.both, title: "", total: 0))
    }

    /// Sectors that could not be put back are not to be tried again once the circuit has others.
    @Test func sectorsNotPutBackAreOverOnceThereAreOthers() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        await retimer.finished()
        try await locked(files.directory.appending(path: "Tracks")) { undo.undo() }
        #expect(retimer.troubled.count == 1 && keptSectors(all[0]) == Self.quarters)
        #expect(await split(retimer, all[0], into: Self.halves) == nil)
        await retimer.finished()
        #expect(retimer.troubled.isEmpty && retimer.activity == nil && keptSectors(all[0]) == Self.halves)
    }

    /// Splitting a session is an edit of it, for a copy of the Logbook elsewhere to take.
    @Test func aSessionSplitIsEdited() async throws {
        defer { files.forget() }
        let old = Date(timeIntervalSince1970: 1_600_000_000)
        let all = try await sessions(2)
        for var entry in all {
            entry.modified = old
            try logbook.save(entry, keepingModified: true)
        }
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        await retimer.finished()
        #expect(try all.allSatisfy { try now($0).modified > old })
    }

    /// What goes forward from memory, by what of the change is made again.
    @Test func onlyLapsByALineThatIsMadeAgainComeFromMemory() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let own = try copy(of: entry, named: "own") {
            $0.lapTiming = $0.lapTiming?.line.map { .own($0, sectors: SectorSpec()) }
        }
        let line = try FileTimingTests.line(at: 60)
        let step = step(of: CircuitChange(key: "Q1", title: "Test", line: line, sectors: Self.quarters))
        step.sessions.note(entry, timed(entry, by: line))
        step.sessions.note(own, splitOnly(own))
        #expect(step.sessions.onlySplit == [own.id])
        #expect(step.sessions(toPutForwardWith: [.line, .sectors]).ids == [entry.id, own.id])
        #expect(step.sessions(toPutForwardWith: .line).ids == [entry.id])
        #expect(step.sessions(toPutForwardWith: .sectors).ids == [own.id])
        step.isMade(.sectors)
        #expect(step.work == .sectors && step.sessions(toPutForwardWith: .sectors).ids == [entry.id, own.id])
        step.made = []
        #expect(
            step.sessions(toPutForwardWith: [.line, .sectors]).ids == [entry.id, own.id], "never saved, and chosen")
        #expect(step.sessions(toPutForwardWith: .sectors).ids == [own.id], "the line was never the circuit's")
    }

    private func timed(_ entry: LogbookEntry, by line: LapLineSpec) -> LogbookEntry {
        var after = entry
        after.lapTiming = .circuit(line, sectors: Self.quarters)
        after.laps.removeLast()
        return after
    }

    private func splitOnly(_ entry: LogbookEntry) -> LogbookEntry {
        var after = entry
        after.lapTiming?.sectors = Self.quarters
        return after
    }

    /// The sectors changed elsewhere after the step was undone: its line is made again, and the laps that come from
    /// memory are split as the circuit is.
    @Test func ofBothTheLineComesAgainUnderSectorsChangedSince() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters, line: line) == nil)
        await retimer.finished()
        undo.undo()
        await retimer.finished()
        try tracks.setTiming(sectors: Self.halves, id: LogbookFilter.circuitKey(of: all[0]))
        undo.redo()
        await retimer.finished()
        #expect(kept(all[0]) == line && keptSectors(all[0]) == Self.halves)
        #expect(try all.allSatisfy { try isSplit($0, into: Self.halves) && now($0).lapTiming?.line == line })
        #expect(
            retimer.activity?.trouble
                == "The circuit's sectors have been changed since, so only the line was redone.")
        undo.undo()
        await retimer.finished()
        #expect(kept(all[0]) == all[0].lapTiming?.line && keptSectors(all[0]) == Self.halves)
        #expect(try all.allSatisfy { try isSplit($0, into: Self.halves) && laps($0) == $0.laps.map(\.seconds) })
    }

    /// The sectors chosen since happen to be those from before the step. It did not put them back, so it does not make
    /// its own again over them.
    @Test func sectorsChosenSinceStayThoughTheyAreAsBefore() async throws {
        defer { files.forget() }
        let first = try await slowSession()
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await split(retimer, first, into: Self.quarters, line: line) == nil)
        await retimer.finished()
        #expect(await split(retimer, first, into: SectorSpec()) == nil)
        await retimer.finished()
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(kept(first) == first.lapTiming?.line && keptSectors(first) == SectorSpec())
        undo.undo()
        await retimer.finished()
        #expect(kept(first) == line && keptSectors(first) == SectorSpec())
        #expect(try isSplit(first, into: SectorSpec()) && now(first).lapTiming?.line == line)
        #expect(retimer.activity?.trouble == nil, "all that was undone is there again")
    }

    /// A step of both, whose sectors were changed since: the line alone goes back, and with Redo alone comes again.
    @Test func ofBothOnlyWhatIsAsItLeftItGoesBack() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters, line: line) == nil)
        await retimer.finished()
        // From an open project, and the sessions brought up to it.
        try tracks.setTiming(sectors: Self.halves, id: LogbookFilter.circuitKey(of: all[0]))
        retimer.follow(.sectors, of: all.map(\.id), title: "", undo: nil)
        await retimer.finished()
        undo.undo()
        await retimer.finished()
        #expect(kept(all[0]) == all[0].lapTiming?.line && keptSectors(all[0]) == Self.halves)
        #expect(try all.allSatisfy { try isSplit($0, into: Self.halves) && laps($0) == $0.laps.map(\.seconds) })
        undo.redo()
        await retimer.finished()
        #expect(kept(all[0]) == line && keptSectors(all[0]) == Self.halves)
        #expect(try all.allSatisfy { try isSplit($0, into: Self.halves) && now($0).lapTiming?.line == line })
    }

    /// The sectors go back under a line that was moved since. The sessions timed by that one keep its laps, as do those
    /// that came in since, and all are split as the circuit is.
    @Test func sectorsGoBackUnderALineMovedSince() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        await retimer.finished()
        let line = try FileTimingTests.line(at: 60)
        try tracks.setTiming(line: line, id: LogbookFilter.circuitKey(of: all[0]))
        retimer.follow(.line, of: all.map(\.id), title: "", undo: nil)
        await retimer.finished()
        let since = try copy(of: now(all[0]), named: "since")
        undo.undo()
        await retimer.finished()
        #expect(kept(all[0]) == line && keptSectors(all[0]) == SectorSpec())
        for entry in all + [since] {
            #expect(try isSplit(entry, into: SectorSpec()) && now(entry).lapTiming?.line == line)
        }
    }

    /// Sessions behind their circuit's sectors before a line was moved are behind them again after its Undo, and that is
    /// offered: not read unasked.
    @Test func whatWasBehindBeforeTheStepIsOnlyOffered() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        try tracks.setTiming(sectors: Self.quarters, id: LogbookFilter.circuitKey(of: all[0]))
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: FileTimingTests.line(at: 60)) == nil)
        await retimer.finished()
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && Set(offered(by: retimer).sectors) == Set(all.map(\.id)))
    }

    /// While a line's sessions are still being read, its sectors are changed: none is lost to the other step.
    @Test func sectorsEditedWhileTheLineIsReadForReachEveryone() async throws {
        defer { files.forget() }
        let all = try await sessions(4)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: line) == nil)
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        await retimer.finished()
        #expect(try all.allSatisfy { try isSplit($0, into: Self.quarters) && now($0).lapTiming?.line == line })
        undo.undo()
        await retimer.finished()
        #expect(try all.allSatisfy { try isSplit($0, into: SectorSpec()) && now($0).lapTiming?.line == line })
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
    }

    /// The bar has Undo while they are being read, and the menu says what putting them forward again is of.
    @Test func sectorsUndoneInTheBarSayWhatWentBack() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        #expect(retimer.activity?.isReading == true && retimer.activity?.canUndo == true)
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        #expect(undo.undoActionName == "Put Back Sectors" && keptSectors(all[0]) == SectorSpec())
        await retimer.finished()
        #expect(try all.map(now) == all)
        undo.undo()
        await retimer.finished()
        #expect(try all.allSatisfy { try isSplit($0, into: Self.quarters) })
    }

    /// Undone half-way, whatever had been read goes back.
    @Test func sectorsUndoneHalfWayLeaveNothing() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let heard = Heard()
        let retimer = retimer(heard)
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        while heard.wrote.isEmpty { await Task.yield() }
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && keptSectors(all[0]) == SectorSpec())
    }

    /// Changed elsewhere since it was undone: said, and out of the menu.
    @Test func sectorsChangedSinceAreNotRedoneOver() async throws {
        defer { files.forget() }
        let all = try await sessions(1)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        await retimer.finished()
        undo.undo()
        try tracks.setTiming(sectors: Self.halves, id: LogbookFilter.circuitKey(of: all[0]))
        undo.redo()
        #expect(
            retimer.activity?.trouble == "The circuit's sectors have been changed since, so nothing was redone.")
        // It goes a moment later.
        for _ in 0..<1000 where undo.canUndo { await Task.yield() }
        #expect(!undo.canUndo && !undo.canRedo, "nothing was, so there is nothing to undo")
        #expect(keptSectors(all[0]) == Self.halves)
    }
}
