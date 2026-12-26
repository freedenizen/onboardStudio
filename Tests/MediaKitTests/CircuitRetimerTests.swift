import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A circuit's start/finish line moved from one of its sessions, and the others timed again (#934): one step of Undo,
/// whole however far the reading has come.
@Suite("A circuit's line moved, and its sessions timed again (#934)", .serialized)
@MainActor
struct CircuitRetimerTests {
    let files = FileTimingTests()
    let undo = UndoManager()
    var logbook: Logbook { files.logbook }
    var tracks: TrackLibrary { files.tracks }

    init() { undo.groupsByEvent = false }

    /// Called for each session as it is about to be written or was: a test does something meanwhile.
    final class Heard {
        var wrote: [Set<UUID>] = []
        var turns: [[UUID]] = []
        var onWrite: () -> Void = {}
    }

    func retimer(_ heard: Heard = Heard(), mappings: LogbookMappings = LogbookMappings()) -> CircuitRetimer {
        let (logbook, tracks) = (logbook, tracks)
        return CircuitRetimer(
            writer: LogbookFigureWriter(logbook: { logbook }, mappings: { mappings }, tracks: { tracks }),
            logbook: { logbook }, mappings: { mappings }, tracks: { tracks },
            wrote: {
                heard.wrote.append($0)
                heard.onWrite()
            }, turnsChanged: { heard.turns.append($0) })
    }

    /// `count` sessions of the same drive, each with a file of its own, timed by the circuit's line at `index`.
    func sessions(_ count: Int, by index: Int = 20) async throws -> [LogbookEntry] {
        try files.save(line: FileTimingTests.line(at: index))
        let first = try await files.add(files.lapless())
        try #require(first.lapTiming?.source == .circuit)
        return try [first] + (1..<count).map { try copy(of: first, named: "copy-\($0)") }
    }

    func copy(of entry: LogbookEntry, named name: String, _ edit: (inout LogbookEntry) throws -> Void = { _ in }) throws
        -> LogbookEntry
    {
        let url = files.directory.appending(path: "\(name).csv")
        try FileManager.default.copyItem(at: #require(entry.resolveFile()), to: url)
        var copy = entry
        copy.id = UUID()
        copy.file = .init(path: url.path, contentHash: name, byteCount: 1, importerID: entry.file.importerID)
        try edit(&copy)
        try logbook.save(copy)
        return try now(copy)
    }

    /// The same drive with the laps its logger counted, added to a Logbook of its own: here it would be the same
    /// session.
    func counted(named name: String, _ edit: (inout LogbookEntry) throws -> Void = { _ in }) async throws
        -> LogbookEntry
    {
        let other = FileTimingTests()
        defer { other.forget() }
        return try await copy(of: other.add(FileTimingTests.counted), named: name, edit)
    }

    func now(_ entry: LogbookEntry) throws -> LogbookEntry { try #require(logbook.entry(id: entry.id)) }

    func move(_ entry: LogbookEntry, to line: LapLineSpec, turns: [TurnName]? = nil) throws -> CircuitLineMove {
        CircuitLineMove(
            key: LogbookFilter.circuitKey(of: entry), title: "Test", line: line,
            pinned: turns.map { [.init(key: LogbookFilter.circuitKey(of: entry), turns: $0)] } ?? [])
    }

    func run(_ retimer: CircuitRetimer, _ entry: LogbookEntry, to line: LapLineSpec, turns: [TurnName]? = nil)
        async throws -> CircuitRetimer.Problem?
    {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        return try await retimer.move(
            move(entry, to: line, turns: turns), timing: entry.id, by: .circuit(line, sectors: SectorSpec()),
            name: "Change Start/Finish", undo: undo)
    }

    /// What the rows above the sessions offer.
    func offered(by retimer: CircuitRetimer) -> TimingsBehind {
        retimer.behind(in: logbook.entries(), definitions: tracks.all())
    }

    func kept(_ entry: LogbookEntry) -> LapLineSpec? {
        tracks.definition(id: LogbookFilter.circuitKey(of: entry))?.startFinish
    }

    // MARK: - Moving it

    @Test func everySessionThatGoesByTheLineIsTimedAgainInOneStep() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let own = try copy(of: all[0], named: "own") { $0.lapTiming = $0.lapTiming?.line.map { .own($0) } }
        let untimed = try copy(of: all[0], named: "untimed") {
            ($0.laps, $0.lapTiming, $0.bestLap, $0.bestLapNumber) = ([], nil, nil, nil)
        }
        let coached = try copy(of: own, named: "coached") {
            $0.coaching = CoachingSettings(dataInputID: InputID($0.id))
            $0.coaching?.reference = .logbook(entryID: all[1].id, lap: 1)
        }
        let line = try FileTimingTests.line(at: 60)
        let expected = try FileTimingTests.seconds(of: #require(all[0].resolveFile()), by: line)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: line) == nil)
        await retimer.finished()
        for entry in try (all + [untimed]).map(now) {
            #expect(entry.laps.map(\.seconds) == expected && entry.lapTiming == .circuit(line, sectors: SectorSpec()))
        }
        #expect(kept(all[0]) == line && retimer.pending.isEmpty && retimer.reading.isEmpty)
        #expect(try now(own) == own)
        #expect(try now(coached).coaching?.reference == .logbook(entryID: all[1].id, lap: nil))
        #expect(undo.undoActionName == "Change Start/Finish")
        undo.undo()
        #expect(try all.map(now) == all && now(untimed) == untimed && now(coached) == coached)
        #expect(kept(all[0]) == all[0].lapTiming?.line && retimer.activity == nil && !undo.canUndo)
        undo.redo()
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.laps.map(\.seconds) == expected })
        #expect(kept(all[0]) == line && undo.canUndo)
    }

    @Test func whatIsLeftOutBeforeTheFirstLapStaysEachSessionsOwn() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let two = try copy(of: first, named: "two") { entry in
            entry.lapTiming = entry.lapTiming?.line.map { .circuit($0.leavingOut(1), sectors: SectorSpec()) }
        }
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, first, to: line.leavingOut(2)) == nil)
        await retimer.finished()
        #expect(kept(first) == line, "the library's own count, not the session's")
        #expect(try now(first).lapTiming?.line == line.leavingOut(2))
        #expect(try now(two).lapTiming?.line == line.leavingOut(1))
    }

    @Test func aLineThatGivesTheSessionNoLapsChangesNothingAtAll() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: FileTimingTests.uncrossed()) == .noLaps)
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line && undo.undoActionName.isEmpty)
        #expect(retimer.activity == nil && retimer.pending.isEmpty)
        try FileManager.default.removeItem(at: #require(all[0].resolveFile()))
        #expect(try await run(retimer, all[0], to: FileTimingTests.line(at: 60)) == .fileNotRead)
        #expect(kept(all[0]) == all[0].lapTiming?.line)
    }

    @Test func aLineThatIsNotKeptChangesNothingEither() async throws {
        defer { files.forget() }
        let entry = try await files.add(files.lapless())
        let retimer = retimer()
        // No definition of the circuit, and none to begin.
        #expect(try await run(retimer, entry, to: FileTimingTests.line(at: 60)) == .lineNotKept)
        #expect(try now(entry) == entry && kept(entry) == nil && undo.undoActionName.isEmpty)
    }

    /// The circuit's first line, on a circuit of three such sessions; Undo leaves neither line nor laps.
    @Test func aCircuitsFirstLineTimesWhatNothingTimed() async throws {
        defer { files.forget() }
        let entry = try await files.add(files.lapless())
        let other = try copy(of: entry, named: "other")
        let own = try await counted(named: "own")
        let line = try FileTimingTests.line(at: 60)
        let key = LogbookFilter.circuitKey(of: entry)
        let move = CircuitLineMove(
            key: key, title: "Test", line: line,
            fresh: TrackDefinition(circuitID: key, name: "Test", latitude: 0, longitude: 0))
        let retimer = retimer()
        undo.beginUndoGrouping()
        let problem = await retimer.move(
            move, timing: entry.id, by: .circuit(line), name: "Change Start/Finish", undo: undo)
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(try problem == nil && now(entry).completeLapCount > 0 && now(other).completeLapCount > 0)
        #expect(try now(own) == own)
        undo.undo()
        #expect(try now(entry) == entry && now(other) == other && tracks.definition(id: key) == nil)
    }

    /// One without a file, and one the new line gives no laps, keep what they had and are said.
    @Test func thoseThatCannotBeReadKeepTheirLapsAndAreCounted() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        try FileManager.default.removeItem(atPath: all[1].file.path)
        // The same drive two degrees away: no line of this circuit is ever crossed.
        try "Time,Latitude,Longitude\n0,1,1\n1,1,1.001\n2,1,1.002\n"
            .write(toFile: all[2].file.path, atomically: true, encoding: .utf8)
        let retimer = retimer()
        let line = try FileTimingTests.line(at: 60)
        let reach = await retimer.reach(moving: LogbookFilter.circuitKey(of: all[0]), to: line, besides: all[0].id)
        #expect(reach.missing == 1 && Set(reach.retiming.due) == Set(all[1...].map(\.id)))
        #expect(try await run(retimer, all[0], to: line) == nil)
        await retimer.finished()
        var tried = all[2]
        tried.circuitLineTried = line
        tried.modified = try now(tried).modified
        #expect(try now(all[1]) == all[1] && now(all[2]) == tried)
        #expect(Set(retimer.left.keys) == Set(all[1...].map(\.id)) && retimer.left[all[1].id] == .missing)
        let activity = try #require(retimer.activity)
        #expect(!activity.isReading && activity.missing == 1 && activity.withoutLaps == 1 && activity.done == 3)
        #expect(activity.summary.hasPrefix("1 session timed again."))
        retimer.dismiss()
        #expect(retimer.activity == nil)
        // The one whose file may be back is behind, and offered again once anything about the circuits changes; the
        // other was tried by this line, and is not.
        #expect(offered(by: retimer).isEmpty)
        retimer.definitionsChanged()
        #expect(retimer.left.isEmpty && offered(by: retimer).line == [all[1].id])
    }
}

/// Undo, Redo, Stop and another move while the sessions are being read (#934).
extension CircuitRetimerTests {
    /// Undo while the second of four is done: those written go back, and the rest are never read. Redo reads on.
    @Test func undoHalfWayTakesBackWhatWasReadAndDropsTheRest() async throws {
        defer { files.forget() }
        let all = try await sessions(4)
        let line = try FileTimingTests.line(at: 60)
        let heard = Heard()
        let retimer = retimer(heard)
        heard.onWrite = { [undo] in if heard.wrote.count == 2 { undo.undo() } }
        // In a group of its own that is closed before the others are read.
        #expect(try await run(retimer, all[0], to: line) == nil)
        #expect(retimer.activity?.line == "Timing 2 of 4 sessions at Test again…")
        await retimer.finished()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
        #expect(retimer.pending.isEmpty && retimer.activity == nil)
        heard.onWrite = {}
        undo.redo()
        #expect(retimer.activity?.line == "Timing 3 of 4 sessions at Test again…")
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == line } && kept(all[0]) == line)
    }

    /// Undo, and Undo and Redo, while a file is being read: what lands is what the circuit has then.
    @Test(arguments: [false, true]) func undoWhileAFileIsReadHoldsForItToo(andRedo: Bool) async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: line) == nil)
        while retimer.reading.isEmpty { await Task.yield() }
        undo.undo()
        #expect(retimer.pending == retimer.reading, "nothing more is to be read")
        if andRedo { undo.redo() }
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == (andRedo ? line : all[0].lapTiming?.line) })
        #expect(kept(all[0]) == (andRedo ? line : all[0].lapTiming?.line))
        if !andRedo { #expect(try all.map(now) == all) }
        #expect(retimer.activity == nil || retimer.activity?.done == retimer.activity?.total)
    }

    @Test func stopLeavesTheRestBehindAndTheStepWhole() async throws {
        defer { files.forget() }
        let all = try await sessions(4)
        let line = try FileTimingTests.line(at: 60)
        let heard = Heard()
        let retimer = retimer(heard)
        heard.onWrite = { [weak retimer] in if heard.wrote.count == 2 { retimer?.stop() } }
        #expect(try await run(retimer, all[0], to: line) == nil)
        await retimer.finished()
        var behind = TimingsBehind(in: logbook.entries(), definitions: tracks.all())
        #expect(behind.line.count == 2 && kept(all[0]) == line)
        // Time Them Again, as a step of its own, whose Undo leaves the line.
        undo.beginUndoGrouping()
        retimer.follow(.line, of: behind.line, title: "Test", undo: undo)
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == line })
        #expect(undo.undoActionName == "Time Sessions Again")
        undo.undo()
        behind = TimingsBehind(in: logbook.entries(), definitions: tracks.all())
        #expect(behind.line.count == 2 && kept(all[0]) == line)
        undo.undo()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
        undo.redo()
        await retimer.finished()
        behind = TimingsBehind(in: logbook.entries(), definitions: tracks.all())
        #expect(behind.line.count == 2, "Redo reads what was read, and not what was stopped")
    }

    /// Moved again while the sessions are read for the first move: each ends on the second line, and two steps of
    /// Undo go back one at a time.
    @Test func aSecondMoveOvertakesTheFirst() async throws {
        defer { files.forget() }
        let all = try await sessions(4)
        let (first, second) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: first) == nil)
        #expect(try await run(retimer, now(all[0]), to: second) == nil)
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == second } && kept(all[0]) == second)
        undo.undo()
        #expect(kept(all[0]) == first)
        #expect(try now(all[0]).lapTiming?.line == first)
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line != second }, "each belongs to the step that timed it")
        #expect(try now(all[3]) == all[3], "the first stopped, and did not read all of them before the second began")
        undo.undo()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
    }

    /// Notes written, and another way of timing chosen, while and after the sessions are read.
    @Test func undoLeavesWhatTheDriverDidSince() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: FileTimingTests.line(at: 60)) == nil)
        await retimer.finished()
        var noted = try now(all[1])
        noted.notes = "Windy"
        try logbook.save(noted)
        var owned = try now(all[2])
        let own = SessionTiming.own(try FileTimingTests.line(at: 100))
        #expect(LogbookReferences.retime(&owned, by: own, through: LogbookMappings(), tracks: tracks) == .read)
        try logbook.save(owned)
        undo.undo()
        #expect(try now(all[1]).notes == "Windy" && now(all[1]).laps == all[1].laps)
        #expect(try now(all[2]).laps == owned.laps && now(all[2]).lapTiming == own)
        #expect(try now(all[0]) == all[0])
    }

    @Test func undoInTheBarIsAnEditThatCanBeTakenBack() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: line) == nil)
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now).allSatisfy { $0.lapTiming?.line == line } && kept(all[0]) == line)
    }

    // MARK: - Before it

    /// A session of an earlier build is timed by the line that is about to go: noted first, it is timed again, and
    /// after Undo it is found to be timed by the line that is back.
    @Test func whatTimedTheSessionsIsNotedBeforeTheLineGoes() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let unnoted = try copy(of: first, named: "unnoted") { $0.lapTiming = nil }
        let counted = try await counted(named: "counted") { $0.lapTiming = nil }
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, first, to: line) == nil)
        await retimer.finished()
        #expect(try now(unnoted).lapTiming?.line == line && now(unnoted).laps == now(first).laps)
        #expect(try now(counted).lapTiming?.source == .file && now(counted).laps == counted.laps)
        undo.undo()
        #expect(try now(unnoted).lapTiming == first.lapTiming && now(unnoted).laps == unnoted.laps)
    }

    // MARK: - Turns

    @Test func pinnedTurnsAreKeptAndGoWithTheLine() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let file = try await counted(named: "file")
        let heard = Heard()
        let retimer = retimer(heard)
        let turns = try FileTimingTests.turns()
        #expect(try await run(retimer, first, to: FileTimingTests.line(at: 60), turns: turns) == nil)
        await retimer.finished()
        let key = LogbookFilter.circuitKey(of: first)
        #expect(tracks.definition(id: key)?.turnNames == turns)
        #expect(heard.turns.count == 1 && heard.turns[0].contains(file.id) && !heard.turns[0].contains(first.id))
        undo.undo()
        #expect(tracks.definition(id: key)?.turnNames.isEmpty == true && heard.turns.count == 2)
        undo.redo()
        // Named since, they are the driver's.
        let names = try FileTimingTests.turns().map { turn in
            var turn = turn
            turn.label += "x"
            return turn
        }
        var definition = try #require(tracks.definition(id: key))
        definition.turnNames = names
        try tracks.save(definition)
        undo.undo()
        #expect(tracks.definition(id: key)?.turnNames == names)
        undo.redo()
        #expect(tracks.definition(id: key)?.turnNames == names, "nor does Redo take them")
    }
}
