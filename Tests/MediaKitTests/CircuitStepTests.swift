import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// What a move of a circuit's line stops, what it says when it is over, and what is offered after it (#934).
extension CircuitRetimerTests {
    /// Without laps, and nothing tried on it.
    func untimed(_ entry: LogbookEntry, named name: String) throws -> LogbookEntry {
        try copy(of: entry, named: name) {
            ($0.laps, $0.lapTiming, $0.bestLap, $0.bestLapNumber) = ([], nil, nil, nil)
        }
    }

    /// Its best lap is quicker by any line than the one it was timed by, so there is something to say of it.
    func slowSession() async throws -> LogbookEntry {
        var entry = try await sessions(1)[0]
        entry.bestLap = 99
        try logbook.save(entry)
        return try now(entry)
    }

    // MARK: - What a move stops

    /// Sessions of the first move are still to be read when a second cannot be made: they are read all the same.
    @Test func aMoveThatFailsStopsNothing() async throws {
        defer { files.forget() }
        let all = try await sessions(4)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: line) == nil)
        let uncrossed = try FileTimingTests.uncrossed()
        let problem = try await retimer.move(
            move(all[0], to: uncrossed), timing: all[0].id, by: .circuit(uncrossed), name: "", undo: nil)
        #expect(problem == .noLaps)
        #expect(retimer.activity?.line.hasSuffix("of 4 sessions at Test again…") == true)
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == line } && kept(all[0]) == line)
        #expect(undo.undoActionName == "Change Start/Finish" && retimer.pending.isEmpty)
        undo.undo()
        #expect(try all.map(now) == all)
    }

    /// Sessions of another circuit, being brought up to its line, are none of this one's.
    @Test func aMoveStopsNothingOfAnotherCircuit() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let (line, others) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        try tracks.save(
            TrackDefinition(circuitID: "elsewhere", name: "Elsewhere", latitude: 1, longitude: 1, startFinish: others))
        let elsewhere = try (0..<3).map { try copy(of: all[0], named: "else-\($0)") { $0.circuitID = "elsewhere" } }
        let retimer = retimer()
        retimer.follow(.line, of: (elsewhere + [all[2]]).map(\.id), title: "", undo: nil)
        #expect(try await run(retimer, all[0], to: line) == nil)
        await retimer.finished()
        #expect(try elsewhere.map(now).allSatisfy { $0.lapTiming?.line == others })
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == line })
        // That one was of the move, and goes back with it.
        undo.undo()
        #expect(try all.map(now) == all)
    }

    // MARK: - What is said when it is over

    @Test func aMoveThatReachesNoOtherSessionIsFinishedToo() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: line) == nil)
        #expect(retimer.activity?.isReading == false && retimer.pending.isEmpty)
        #expect(retimer.activity?.summary.hasPrefix("1 session timed again. Its best lap changed") == true)
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        #expect(try now(entry) == entry && retimer.activity == nil)
        #expect(undo.undoActionName == "Put Back Start/Finish", "what the menu does now, and not what was done")
        undo.undo()
        #expect(try now(entry).lapTiming?.line == line && undo.redoActionName == "Put Back Start/Finish")
    }

    /// The bar's Undo is of the last move: the line of an earlier one is not put back over it, nor over a line that
    /// was placed elsewhere, or imported, since.
    @Test func undoInTheBarPutsNoLineOverOnePlacedSince() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let (first, second) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: first) == nil)
        let earlier = try #require(retimer.onShow)
        #expect(try await run(retimer, now(entry), to: second) == nil)
        #expect(retimer.onShow !== earlier)
        // Placed in another window: the Logbook hears of it a moment later.
        retimer.summaries = [earlier]
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        #expect(kept(entry) == second)
        #expect(retimer.activity?.trouble?.contains("can no longer be undone here") == true)
        #expect(retimer.activity?.canTryAgain == false, "it would not help")
        #expect(try now(entry).lapTiming?.line == second)
        retimer.dismiss()
        #expect(retimer.activity == nil)
        retimer.summaries = [earlier]
        retimer.show()
        try #require(retimer.activity != nil)
        retimer.definitionsChanged()
        #expect(retimer.activity == nil)
    }

    /// A second move, taken back while its sessions are read, does not bring back what was said of the first: that was
    /// of sessions as they were before it, whether they had all been read then or not.
    @Test(arguments: [false, true]) func whatWasSaidOfAnEarlierMoveStaysAway(isRead: Bool) async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        for index in 0..<2 { _ = try copy(of: entry, named: "other-\(index)") }
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        if isRead {
            await retimer.finished()
            #expect(retimer.activity?.isReading == false)
        }
        #expect(try await run(retimer, now(entry), to: FileTimingTests.line(at: 100)) == nil)
        #expect(retimer.activity?.isReading == true)
        undo.undo()
        await retimer.finished()
        #expect(retimer.activity == nil && retimer.summaries.isEmpty)
    }

    /// The menu's Undo of a move whose line is not there any more leaves the one that is.
    @Test func undoLeavesALinePlacedSince() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let (line, since) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: line) == nil)
        try tracks.setTiming(line: since, id: LogbookFilter.circuitKey(of: entry))
        undo.undo()
        #expect(try kept(entry) == since && now(entry) == entry)
        undo.redo()
        #expect(kept(entry) == since)
    }

    // MARK: - What is offered after it

    @Test func sessionsWithNoLapsAreOfferedAfterStopAndNotOnceTried() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let waiting = try (0..<3).map { try untimed(first, named: "untimed-\($0)") }
        try "Time,Latitude,Longitude\n0,1,1\n1,1,1.001\n2,1,1.002\n"
            .write(toFile: waiting[1].file.path, atomically: true, encoding: .utf8)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, first, to: line) == nil)
        #expect(offered(by: retimer).isEmpty, "they are being read")
        retimer.stop()
        await retimer.finished()
        let left = offered(by: retimer).untimed
        #expect(try left.count == waiting.map(now).count { $0.isUntimed } && left.count >= 2)
        retimer.follow(.line, of: left, title: "Test", undo: nil)
        await retimer.finished()
        #expect(try now(waiting[0]).lapTiming?.line == line && now(waiting[2]).lapTiming?.line == line)
        #expect(retimer.left == [waiting[1].id: .unreadable] && offered(by: retimer).isEmpty)
        // At the next launch: it was tried, which is kept with it. Another line has not been.
        #expect(offered(by: self.retimer()).isEmpty)
        try tracks.setTiming(line: FileTimingTests.line(at: 100), id: LogbookFilter.circuitKey(of: first))
        #expect(offered(by: self.retimer()).untimed == [waiting[1].id])
    }

    /// Added at a circuit whose line it does not cross, it was tried then.
    @Test func aFileItsCircuitsLineGivesNoLapsIsNotOffered() async throws {
        defer { files.forget() }
        try files.save(line: FileTimingTests.uncrossed())
        let entry = try await files.add(files.lapless())
        #expect(try entry.isUntimed && entry.circuitLineTried == FileTimingTests.uncrossed())
        #expect(offered(by: retimer()).isEmpty)
        try files.save(line: FileTimingTests.line(at: 60))
        #expect(offered(by: retimer()).untimed == [entry.id])
        // Nor is it noted of one that has laps.
        let other = FileTimingTests()
        defer { other.forget() }
        try other.save(line: FileTimingTests.line(at: 60))
        #expect(try await other.add(other.lapless()).circuitLineTried == nil)
    }

    /// Being read, or not to be read in this run: neither is offered.
    @Test func whatIsBeingReadOrCouldNotBeIsNotOffered() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        try FileManager.default.removeItem(atPath: all[1].file.path)
        try tracks.setTiming(line: FileTimingTests.line(at: 60), id: LogbookFilter.circuitKey(of: all[0]))
        let retimer = retimer()
        #expect(Set(offered(by: retimer).line) == Set(all.map(\.id)))
        retimer.follow(.line, of: [all[0].id, all[1].id], title: "", undo: nil)
        #expect(offered(by: retimer).line == [all[2].id])
        await retimer.finished()
        #expect(offered(by: retimer).line == [all[2].id])
    }
}

/// What cannot be written, what a move of one configuration's line leaves, and the turns of the others (#934).
extension CircuitRetimerTests {
    /// Has nothing be written in `folder` while `body` runs.
    func locked<T>(_ folder: URL, _ body: () async throws -> T) async throws -> T {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        return try await body()
    }

    /// Neither the line nor the sessions go back where one of them cannot, and it is said, with a way to try again.
    @Test(arguments: ["Logbook", "Tracks"]) func whatCannotBeUndoneIsSaidAndStaysWhole(folder: String) async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: line) == nil)
        await retimer.finished()
        let read = try all.map(now)
        try await locked(files.directory.appending(path: folder)) { () throws in
            undo.undo()
            #expect(try all.map(now) == read && kept(all[0]) == line)
            #expect(retimer.activity?.trouble?.contains("so nothing was undone") == true)
            // It goes nowhere by itself.
            retimer.definitionsChanged()
            retimer.tryAgain()
            #expect(retimer.activity?.trouble != nil)
        }
        undo.beginUndoGrouping()
        retimer.tryAgain()
        undo.endUndoGrouping()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line && retimer.activity == nil)
        // Then there is something to put forward again; and where that fails, the same.
        try await locked(files.directory.appending(path: folder)) { () throws in
            undo.undo()
            #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
            #expect(retimer.activity?.trouble?.contains("so nothing was redone") == true)
        }
        retimer.dismiss()
        #expect(retimer.activity == nil)
    }

    /// The line cannot be kept, so the session it was placed on goes back too.
    @Test func aLineThatCannotBeWrittenLeavesTheSessionAsItWas() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        try await locked(files.directory.appending(path: "Tracks")) { () async throws in
            #expect(try await run(retimer, all[0], to: FileTimingTests.line(at: 60)) == .lineNotKept)
        }
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
        #expect(undo.undoActionName.isEmpty && retimer.pending.isEmpty && retimer.activity == nil)
    }

    /// Read while its step was being undone, and not to be put back: said, and put back when tried again.
    @Test func whatLandsAfterUndoAndCannotBePutBackIsSaid() async throws {
        defer { files.forget() }
        let timed = try await sessions(1)[0]
        _ = try splitInTwo(timed)
        let retimer = retimer()
        retimer.follow(.sectors, of: [timed.id], title: "", undo: nil)
        await retimer.finished()
        let step = CircuitTimingStep(
            name: "", backName: "", kept: nil, due: [], activity: CircuitTimingActivity(.sectors, title: "", total: 1))
        step.isTakenBack = true
        step.late.note(timed, try now(timed))
        try await locked(files.logbook.directory) {
            retimer.takeBackLate(step)
            #expect(retimer.activity?.trouble?.contains("kept laps that were undone") == true)
        }
        retimer.tryAgain()
        #expect(try now(timed) == timed && retimer.activity == nil)
    }

    // MARK: - A configuration's own line

    /// Keyed to the configuration, the usual layout's line and sessions stay, and Undo leaves no definition of it.
    @Test func aConfigurationsFirstLineIsItsOwnAndGoesAgain() async throws {
        defer { files.forget() }
        let usual = try await sessions(1)[0]
        let short = try copy(of: usual, named: "short") { $0.configuration = "Short" }
        let other = try copy(of: short, named: "other")
        let line = try FileTimingTests.line(at: 60)
        let key = LogbookFilter.circuitKey(of: short)
        let move = CircuitLineMove(
            key: key, title: "Test, Short", line: line,
            fresh: TrackDefinition(
                circuitID: short.circuitID, configuration: "Short", name: "Test", latitude: 0, longitude: 0))
        let retimer = retimer()
        undo.beginUndoGrouping()
        let problem = await retimer.move(
            move, timing: short.id, by: .circuit(line, configuration: "Short", sectors: SectorSpec()),
            name: "Change Start/Finish", undo: undo)
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(problem == nil && kept(short) == line && kept(usual) == usual.lapTiming?.line)
        #expect(try now(usual) == usual && now(other).lapTiming?.line == line)
        #expect(try now(other).lapTiming?.configuration == "Short")
        undo.undo()
        #expect(tracks.definition(id: key) == nil && kept(usual) == usual.lapTiming?.line)
        #expect(try [usual, short, other].map(now) == [usual, short, other])
    }

    // MARK: - Turns

    /// A goal on a numbered turn of a configuration that goes by the usual layout's line keeps its bend when that is
    /// moved: the turns are pinned from a session driven on it, before any is read again.
    @Test func turnsOfAConfigurationThatGoesByTheLineArePinnedToo() async throws {
        defer { files.forget() }
        let usual = try await sessions(1)[0]
        let short = try copy(of: usual, named: "short") { $0.configuration = "Short" }
        let own = try copy(of: usual, named: "own") { $0.configuration = "Own" }
        try files.save("Own", line: FileTimingTests.line(at: 20))
        let line = try FileTimingTests.line(at: 100)
        let (key, its) = (LogbookFilter.circuitKey(of: usual), LogbookFilter.circuitKey(of: short))
        let label = try #require(short.corners.first?.label)
        let goals = [its, LogbookFilter.circuitKey(of: own)].map {
            Goal(circuitKey: $0, target: .cornerTime(label: label, seconds: 6))
        }
        let heard = Heard()
        let retimer = retimer(heard)
        #expect(await retimer.pins(moving: key, to: line, goals: [], plan: { _ in nil }).isEmpty)
        #expect(await retimer.pins(moving: its, to: line, goals: goals, plan: { _ in nil }).isEmpty)
        let pins = await retimer.pins(moving: key, to: line, goals: goals, plan: { _ in nil })
        #expect(Array(pins.keys) == [its])
        let names = try #require(pins[its]?.names)
        #expect(names.map(\.label) == short.corners.map(\.label))
        var move = try move(usual, to: line)
        move.pinned = [
            .init(
                key: its, turns: names,
                fresh: TrackDefinition(
                    circuitID: short.circuitID, configuration: "Short", name: "Test", latitude: 0, longitude: 0))
        ]
        undo.beginUndoGrouping()
        let problem = await retimer.move(
            move, timing: usual.id, by: .circuit(line, sectors: SectorSpec()), name: "Change Start/Finish", undo: undo)
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(problem == nil && tracks.definition(id: its)?.turnNames == names && kept(short) == nil)
        // Its laps begin elsewhere, and the bend the goal is on is called what it was.
        let bend = try #require(short.corners.first)
        let after = try now(short).corners
        #expect(try now(short).lapTiming?.line == line && after.map(\.label) != short.corners.map(\.label))
        #expect(Set(after.map(\.label)) == Set(short.corners.map(\.label)))
        #expect(after.contains { $0.label == bend.label })
        undo.undo()
        #expect(tracks.definition(id: its) == nil && kept(usual) == usual.lapTiming?.line)
        #expect(try now(short) == short)
        // With no session of it to be read, nothing can be said of its turns.
        try FileManager.default.removeItem(atPath: short.file.path)
        #expect(await retimer.pins(moving: key, to: line, goals: goals, plan: { _ in nil }).isEmpty)
    }

    /// The line and the turns of every configuration are written whole or not at all.
    @Test func pinnedTurnsGoBackToWhatTheyWereToTheLast() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let key = LogbookFilter.circuitKey(of: first)
        var definition = try #require(tracks.definition(id: key))
        (definition.cornerLabels, definition.turnsSetByHand) = (["Hairpin", "Esses"], true)
        try tracks.save(definition)
        let retimer = retimer()
        let turns = try FileTimingTests.turns()
        #expect(try await run(retimer, first, to: FileTimingTests.line(at: 60), turns: turns) == nil)
        await retimer.finished()
        var now = try #require(tracks.definition(id: key))
        #expect(now.turnNames == turns && now.cornerLabels.isEmpty)
        undo.undo()
        now = try #require(tracks.definition(id: key))
        #expect(now.turnNames.isEmpty && now.cornerLabels == ["Hairpin", "Esses"] && now.turnsSetByHand)
        #expect(now.startFinish == definition.startFinish)
    }

    /// The circuit's sectors changed while a session is read by the ones before.
    @Test func aReadingIntoTheSectorsBeforeDoesNotLand() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let (key, logbook, tracks) = (LogbookFilter.circuitKey(of: entry), logbook, tracks)
        _ = try splitInTwo(entry)
        let since = SectorSpec(mode: .equalDistance, count: 4)
        let once = LogbookMappingReadingTests.Once()
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        let written = await writer.write(entry.id, keepingModified: true) { entry, mappings, tracks in
            let outcome = LogbookReferences.followSectors(of: &entry, through: mappings, tracks: tracks)
            once { try? tracks?.setTiming(sectors: since, id: key) }
            return outcome
        }
        #expect(written.outcome == .read && once.runs == 2 && written.entry?.lapTiming?.sectors == since)
        #expect(written.entry?.sectorCount == 4)
    }
}
