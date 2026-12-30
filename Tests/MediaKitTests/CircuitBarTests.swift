import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// What the bar at the foot of the Logbook's list says and when, and what the Edit menu keeps meanwhile (#934).
extension CircuitRetimerTests {
    var logbookFolder: URL { files.directory.appending(path: "Logbook") }

    /// `count` sessions of another circuit that are behind its line.
    private func elsewhere(_ count: Int, of entry: LogbookEntry) throws -> [LogbookEntry] {
        try tracks.save(
            TrackDefinition(
                circuitID: "elsewhere", name: "Elsewhere", latitude: 1, longitude: 1,
                startFinish: FileTimingTests.line(at: 100)))
        return try (0..<count).map { try copy(of: entry, named: "else-\($0)") { $0.circuitID = "elsewhere" } }
    }

    /// Follows `ids` as one step of Undo.
    private func follow(
        _ retimer: CircuitRetimer, _ ids: [LogbookEntry], _ work: CircuitTimingActivity.Work = .line
    ) {
        undo.beginUndoGrouping()
        retimer.follow(work, of: ids.map(\.id), title: "Elsewhere", undo: undo)
        undo.endUndoGrouping()
    }

    /// Waits for a step that could not be undone or redone to be back in its place in the menu.
    private func settled(_ step: CircuitTimingStep) async throws {
        for _ in 0..<1000 where step.isOutOfPlace { await Task.yield() }
        try #require(!step.isOutOfPlace)
    }

    // MARK: - What could not be undone

    /// While another circuit's sessions are read, the bar says so over them, and goes on saying it when they are; the
    /// Edit menu has the step where it was, with what was done before it, so nothing hangs on the bar.
    @Test func whatCannotBeUndoneStaysInTheMenuAndIsSaidOverWhatIsRead() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let line = try FileTimingTests.line(at: 60)
        let others = try elsewhere(3, of: entry)
        let retimer = retimer()
        let before = NSObject()
        undo.beginUndoGrouping()
        undo.registerUndo(withTarget: before) { _ in }
        undo.setActionName("Earlier Edit")
        undo.endUndoGrouping()
        #expect(try await run(retimer, entry, to: line) == nil)
        let step = try #require(retimer.onShow)
        retimer.follow(.line, of: others.map(\.id), title: "Elsewhere", undo: nil)
        #expect(retimer.activity?.isReading == true && retimer.activity?.trouble == nil)
        try await locked(logbookFolder) { () throws in
            undo.undo()
            #expect(retimer.activity?.trouble?.contains("nothing was undone") == true)
        }
        try await settled(step)
        #expect(undo.undoActionName == "Change Start/Finish" && !undo.canRedo)
        await retimer.finished()
        #expect(try others.map(now).allSatisfy { $0.lapTiming?.line != entry.lapTiming?.line })
        #expect(retimer.activity?.trouble != nil && retimer.activity?.canTryAgain == true)
        retimer.dismiss()
        #expect(retimer.activity?.trouble == nil && undo.undoActionName == "Change Start/Finish")
        undo.undo()
        #expect(try now(entry) == entry && kept(entry) == entry.lapTiming?.line)
        #expect(undo.undoActionName == "Earlier Edit" && undo.redoActionName == "Change Start/Finish")
    }

    /// The same of Redo, with a later step there to be redone after it.
    @Test func whatCannotBeRedoneStaysToBeRedone() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let (line, second) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: line) == nil)
        let step = try #require(retimer.onShow)
        #expect(try await run(retimer, now(entry), to: second) == nil)
        undo.undo()
        undo.undo()
        #expect(try now(entry) == entry && !undo.canUndo)
        try await locked(logbookFolder) { () throws in
            undo.redo()
            #expect(retimer.activity?.trouble?.contains("nothing was redone") == true)
        }
        try await settled(step)
        #expect(!undo.canUndo && undo.redoActionName == "Change Start/Finish")
        undo.redo()
        #expect(retimer.activity?.trouble == nil, "it is done now")
        #expect(try now(entry).lapTiming?.line == line && kept(entry) == line)
        undo.redo()
        #expect(kept(entry) == second && !undo.canRedo)
    }

    /// Tried again from the bar, before the menu has it back or after, it is there once.
    @Test(arguments: [false, true]) func triedAgainItIsInTheMenuOnce(isBack: Bool) async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        try await locked(logbookFolder) { undo.undo() }
        let step = try #require(retimer.onShow)
        if isBack { try await settled(step) }
        undo.beginUndoGrouping()
        retimer.tryAgain()
        undo.endUndoGrouping()
        for _ in 0..<50 { await Task.yield() }
        #expect(try now(entry) == entry && undo.undoActionName == "Put Back Start/Finish" && !undo.canRedo)
        undo.undo()
        #expect(try now(entry) != entry)
        #expect(undo.undoActionName != "Change Start/Finish", "the one from before is not there as well")
    }

    /// Said of a line that is moved again, it is over.
    @Test func whatCouldNotBeUndoneOfTheLineBeforeIsOver() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let second = try FileTimingTests.line(at: 100)
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        let step = try #require(retimer.onShow)
        try await locked(logbookFolder) { undo.undo() }
        try await settled(step)
        #expect(retimer.activity?.trouble != nil)
        #expect(try await run(retimer, now(entry), to: second) == nil)
        #expect(retimer.troubled.isEmpty && retimer.activity?.trouble == nil && kept(entry) == second)
        undo.undo()
        undo.undo()
        #expect(try now(entry) == entry)
    }

    /// Laps that could not be put back can still be when the line is moved again: that writes no line.
    @Test func lapsThatWereLeftCanStillBePutBackAfterTheNextMove() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        let first = try FileTimingTests.line(at: 60)
        #expect(try await run(retimer, all[0], to: first) == nil)
        await retimer.finished()
        let landed = try now(all[1])
        undo.undo()
        // As if it had been read while the step was undone. Its date stays the one noted below, which is to the second:
        // with a later one, it was edited since, and keeps that (#1053).
        try logbook.save(landed, keepingModified: true)
        let step = try CircuitTimingStep(
            name: "", backName: "", kept: KeptCircuit(move(all[0], to: first), in: tracks), due: [],
            activity: CircuitTimingActivity(.line, title: "", total: 1))
        step.isTakenBack = true
        step.late.note(all[1], landed)
        try await locked(logbookFolder) { retimer.takeBackLate(step) }
        #expect(try await run(retimer, all[0], to: FileTimingTests.line(at: 100)) == nil)
        await retimer.finished()
        #expect(retimer.activity?.trouble?.contains("kept laps that were undone") == true)
        undo.undo()
        #expect(try now(all[1]).lapTiming?.line == first, "as the move found it")
        retimer.tryAgain()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
        #expect(retimer.troubled.isEmpty)
    }

    /// Tried again after the line was placed elsewhere, what could not be redone is gone from the menu, back in its
    /// place there or not.
    @Test(arguments: [false, true]) func triedAgainOverALinePlacedSinceItIsGone(isBack: Bool) async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let since = try FileTimingTests.line(at: 100)
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        undo.undo()
        try await locked(logbookFolder) { undo.redo() }
        let step = try #require(retimer.onShow)
        if isBack { try await settled(step) }
        try tracks.setTiming(line: since, id: LogbookFilter.circuitKey(of: entry))
        retimer.tryAgain()
        #expect(retimer.activity?.trouble?.contains("placed elsewhere since") == true)
        #expect(!undo.canRedo && !undo.canUndo)
        for _ in 0..<50 { await Task.yield() }
        #expect(!undo.canRedo && !undo.canUndo, "nor does it come back")
        #expect(try now(entry) == entry && kept(entry) == since)
    }

    /// The window's undo manager opens and closes its groups itself, once round the run loop.
    @Test func aWindowsUndoManagerKeepsItsPlaceToo() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let undo = UndoManager()
        #expect(undo.groupsByEvent)
        let turn = { try await Task.sleep(for: .milliseconds(20)) }
        let (line, before) = (try FileTimingTests.line(at: 60), NSObject())
        undo.registerUndo(withTarget: before) { _ in }
        undo.setActionName("Earlier Edit")
        try await turn()
        try #require(undo.groupingLevel == 0, "the run loop closed the group")
        let retimer = retimer()
        #expect(
            try await retimer.make(
                move(entry, to: line), timing: entry.id, by: .circuit(line, sectors: SectorSpec()),
                name: "Change Start/Finish", undo: undo) == nil)
        try await turn()
        try await locked(logbookFolder) { undo.undo() }
        try await turn()
        #expect(undo.undoActionName == "Change Start/Finish" && !undo.canRedo)
        undo.undo()
        try await turn()
        #expect(try now(entry) == entry && undo.undoActionName == "Earlier Edit")
        try await locked(logbookFolder) { undo.redo() }
        try await turn()
        #expect(undo.undoActionName == "Earlier Edit" && undo.redoActionName == "Change Start/Finish")
        undo.redo()
        #expect(kept(entry) == line && !undo.canRedo)
        await retimer.finished()
    }

    // MARK: - What is said, and when

    /// A step with nothing to say leaves what another had to.
    @Test func whatHasNothingToSayTakesNoOthersPlace() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let others = try elsewhere(2, of: now(entry)).map { other in
            var other = other
            other.bestLap = nil
            try logbook.save(other)
            return try now(other)
        }
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        let said = try #require(retimer.activity?.summary)
        follow(retimer, others)
        #expect(retimer.activity?.isReading == true)
        await retimer.finished()
        #expect(retimer.activity?.summary == said && retimer.activity?.isReading == false)
    }

    /// Finished at once while another circuit's sessions are read, a move is said when those are, before what is said
    /// of them; and what has been read gives way to the next.
    @Test func whatIsFinishedWhileOthersAreReadIsSaidAfterThem() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let others = try elsewhere(3, of: entry)
        let retimer = retimer()
        follow(retimer, others)
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        #expect(retimer.activity?.isReading == true && retimer.activity?.title == "Elsewhere")
        await retimer.finished()
        #expect(retimer.activity?.summary.hasPrefix("1 session timed again. Its best lap changed") == true)
        #expect(retimer.activity?.title == "Test")
        retimer.dismiss()
        #expect(retimer.activity?.summary.hasPrefix("3 sessions timed again.") == true)
        // Read now, it goes when there is more to say.
        var again = try now(entry)
        again.bestLap = 99
        try logbook.save(again)
        #expect(try await run(retimer, now(entry), to: FileTimingTests.line(at: 100)) == nil)
        #expect(retimer.activity?.title == "Test" && retimer.summaries.count == 1)
        retimer.dismiss()
        #expect(retimer.activity == nil)
    }

    /// The sessions a summary is of are timed yet another way: it is over, whatever comes of that.
    @Test func whatWasSaidOfSessionsTimedAgainIsOver() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        let others = try elsewhere(1, of: entry)
        let retimer = retimer()
        follow(retimer, others)
        await retimer.finished()
        #expect(retimer.activity?.hasSummary == true)
        try tracks.setTiming(line: FileTimingTests.line(at: 60), id: "elsewhere")
        follow(retimer, others)
        #expect(retimer.summaries.isEmpty)
        await retimer.finished()
    }

    /// The line is changed elsewhere while its sessions are still read: nothing is said that Undo could not take back.
    @Test func aLineChangedWhileItsSessionsAreReadHasNoUndoInTheBar() async throws {
        defer { files.forget() }
        let entry = try await slowSession()
        for index in 0..<2 { _ = try copy(of: entry, named: "other-\(index)") }
        let since = try FileTimingTests.line(at: 100)
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == nil)
        try tracks.setTiming(line: since, id: LogbookFilter.circuitKey(of: entry))
        #expect(retimer.activity?.isReading == true)
        await retimer.finished()
        #expect(retimer.activity == nil && kept(entry) == since)
        // The menu's Undo still has the laps from before.
        undo.undo()
        #expect(try now(entry) == entry && kept(entry) == since)
    }

    // MARK: - A move that fails

    /// Another session is shown as read while the move's own is being written: once the move has failed, nothing waits.
    @Test func aMoveThatFailsLeavesNothingWaiting() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let (logbook, tracks) = (logbook, tracks)
        let uncrossed = try FileTimingTests.uncrossed()
        var retimer: CircuitRetimer?
        var wasPending = false
        // Asked for as the file is about to be read, which is when another step may be shown.
        let meanwhile = {
            retimer?.show()
            wasPending = wasPending || retimer?.pending == [entry.id]
            return LogbookMappings()
        }
        let made = CircuitRetimer(
            writer: LogbookFigureWriter(logbook: { logbook }, mappings: meanwhile, tracks: { tracks }),
            logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        retimer = made
        let problem = try await made.make(
            move(entry, to: uncrossed), timing: entry.id, by: .circuit(uncrossed), name: "", undo: nil)
        #expect(problem == .noLaps && wasPending && made.pending.isEmpty)
        try tracks.setTiming(line: FileTimingTests.line(at: 60), id: LogbookFilter.circuitKey(of: entry))
        #expect(offered(by: made).line == [entry.id])
    }

    /// The line cannot be kept and the Logbook cannot be written either, a moment after the session was: what is true
    /// is said, and Undo has the laps from before.
    @Test func lapsThatCannotBePutBackAreSaidAndUndone() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let line = try FileTimingTests.line(at: 60)
        let folders = [logbookFolder, files.directory.appending(path: "Tracks")]
        func allow(_ mode: Int) {
            for folder in folders {
                try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path)
            }
        }
        defer { allow(0o755) }
        let heard = Heard()
        heard.onWrite = { allow(0o555) }
        let retimer = retimer(heard)
        #expect(try await run(retimer, all[0], to: line) == .lapsNotPutBack)
        allow(0o755)
        heard.onWrite = {}
        #expect(try now(all[0]).lapTiming?.line == line && kept(all[0]) == all[0].lapTiming?.line)
        #expect(retimer.pending.isEmpty && undo.undoActionName == "Change Start/Finish")
        undo.undo()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
        // Redo does the whole of what was asked for.
        undo.redo()
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == line } && kept(all[0]) == line)
    }

    // MARK: - Redo after the circuit has another line

    @Test func nothingIsRedoneOverALinePlacedSince() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let since = try FileTimingTests.line(at: 100)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: FileTimingTests.line(at: 60)) == nil)
        await retimer.finished()
        undo.undo()
        try tracks.setTiming(line: since, id: LogbookFilter.circuitKey(of: all[0]))
        undo.redo()
        #expect(try all.map(now) == all && kept(all[0]) == since)
        #expect(retimer.activity?.trouble?.contains("so nothing was redone") == true)
        #expect(retimer.activity?.canTryAgain == false)
        #expect(!undo.canRedo, "the step is gone")
        for _ in 0..<1000 where undo.canUndo { await Task.yield() }
        #expect(!undo.canUndo, "nor is there an empty one in its place")
        retimer.dismiss()
        #expect(retimer.activity == nil)
    }

    /// Sessions only brought up to their circuit are brought up to it as it is when that is redone.
    @Test func redoOfTimingSessionsAgainGoesByTheLineThereIsNow() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let others = try elsewhere(2, of: entry)
        let retimer = retimer()
        follow(retimer, others)
        await retimer.finished()
        undo.undo()
        #expect(try others.map(now) == others)
        let since = try FileTimingTests.line(at: 60)
        try tracks.setTiming(line: since, id: "elsewhere")
        undo.redo()
        #expect(try others.map(now) == others, "not the laps by the line before")
        await retimer.finished()
        #expect(try others.map(now).allSatisfy { $0.lapTiming?.line == since })
        undo.undo()
        #expect(try others.map(now) == others)
    }

    @Test func redoOfReadingSectorsGoesByThoseThereAreNow() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        _ = try splitInTwo(entry)
        let retimer = retimer()
        follow(retimer, [entry], .sectors)
        await retimer.finished()
        #expect(try now(entry).sectorCount == 2)
        undo.undo()
        let since = SectorSpec(mode: .equalDistance, count: 4)
        try tracks.setTiming(sectors: since, id: LogbookFilter.circuitKey(of: entry))
        undo.redo()
        await retimer.finished()
        #expect(try now(entry).sectorCount == 4 && now(entry).lapTiming?.sectors == since)
    }

    /// Read while its step was undone, and not to be put back: it is the step's again once that is redone.
    @Test func whatCouldNotBePutBackGoesBackWithTheNextUndo() async throws {
        defer { files.forget() }
        let timed = try await sessions(1)[0]
        _ = try splitInTwo(timed)
        let retimer = retimer()
        retimer.follow(.sectors, of: [timed.id], title: "", undo: nil)
        await retimer.finished()
        let step = CircuitTimingStep(
            name: "", backName: "", kept: nil, due: [timed.id],
            activity: CircuitTimingActivity(.sectors, title: "", total: 1))
        step.isTakenBack = true
        step.late.note(timed, try now(timed))
        try await locked(logbookFolder) { retimer.takeBackLate(step) }
        retimer.dismiss()
        undo.beginUndoGrouping()
        retimer.register(step, undo, name: "Read Sectors Again")
        undo.endUndoGrouping()
        undo.undo()
        await retimer.finished()
        #expect(try !step.isTakenBack && step.late.isEmpty && now(timed) != timed)
        undo.redo()
        #expect(try now(timed) == timed)
    }

    // MARK: - What is offered to be timed

    /// A session of an earlier build with no laps says nothing of the line its import tried: that was the one that
    /// came with the app, so only a line placed since is offered, and once.
    @Test func aSessionFromBeforeIsNotOfferedTheLineItsImportTried() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let shipped = try FileTimingTests.uncrossed()
        let builtIn = files.directory.appending(path: "BuiltIn")
        let key = LogbookFilter.circuitKey(of: first)
        var definition = try #require(tracks.definition(id: key))
        definition.startFinish = shipped
        try TrackLibrary(directory: builtIn).save(definition)
        try tracks.remove(id: key)
        let library = TrackLibrary(directory: tracks.directory, builtIn: builtIn)
        let earlier = try untimed(first, named: "earlier")
        try logbook.remove(id: first.id)
        let logbook = logbook
        func retimer() -> CircuitRetimer {
            CircuitRetimer(
                writer: LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { library }),
                logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { library })
        }
        func offered() -> [UUID] { retimer().behind(in: logbook.entries(), definitions: library.all()).untimed }
        #expect(library.definition(id: key)?.startFinish == shipped && offered().isEmpty)
        // Nor with a plan of the driver's own over it, or the same line saved as theirs.
        try library.remember(NextSessionPlan(experiments: []), id: key) { nil }
        try library.setTiming(line: shipped.leavingOut(1), id: key)
        #expect(offered().isEmpty)
        var placed = shipped
        placed.latitude += 0.001
        try library.setTiming(line: placed, id: key)
        #expect(offered() == [earlier.id])
        let retimer = retimer()
        retimer.follow(.line, of: [earlier.id], title: "", undo: nil)
        await retimer.finished()
        #expect(try now(earlier).circuitLineTried == placed && offered().isEmpty)
        // The shipped one again: tried as little as ever, as far as this one says, which notes another.
        try library.setTiming(line: shipped, id: key)
        #expect(offered() == [earlier.id])
    }

    /// Added by this build where no line was, it is offered the first there is.
    @Test func aSessionAddedWhereNoLineWasIsOfferedTheFirst() async throws {
        defer { files.forget() }
        let entry = try await files.add(files.lapless())
        #expect(entry.isUntimed && entry.circuitLineTried == nil && offered(by: retimer()).isEmpty)
        try files.save(line: FileTimingTests.line(at: 60))
        #expect(offered(by: retimer()).untimed == [entry.id])
    }

    /// The file is read and gives no position, by a mapping that takes it from elsewhere: no line was tried on it.
    @Test func aLineIsNotTriedOnAFileThatGivesNoPosition() async throws {
        defer { files.forget() }
        let entry = try untimed(try await sessions(1)[0], named: "unplaced")
        let lines = try String(contentsOfFile: entry.file.path, encoding: .utf8).split(separator: "\n")
        try "Time,Speed\n0,10\n1,11\n2,12\n".write(toFile: entry.file.path, atomically: true, encoding: .utf8)
        #expect(lines.count > 3)
        var read = entry
        #expect(
            LogbookReferences.followLine(of: &read, through: LogbookMappings(), tracks: tracks) == .unreadable)
        #expect(read == entry && read.circuitLineTried == nil)
        try "Time,Latitude,Longitude\n0,1,1\n1,1,1.001\n2,1,1.002\n"
            .write(toFile: entry.file.path, atomically: true, encoding: .utf8)
        #expect(
            LogbookReferences.followLine(of: &read, through: LogbookMappings(), tracks: tracks) == .unreadable)
        #expect(read.circuitLineTried == entry.circuitLine { _ in kept(entry) }?.line)
    }
}
