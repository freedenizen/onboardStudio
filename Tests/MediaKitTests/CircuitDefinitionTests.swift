import Foundation
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// A circuit's definition imported, put back to the app's or taken away from its card (#934): with no session in hand,
/// in one step of Undo, and no session's laps changed by anything but its line.
extension CircuitRetimerTests {
    static let turns = [TurnName(label: "Hairpin", latitude: 50, longitude: 6)]

    func change(_ retimer: CircuitRetimer, _ change: CircuitChange, name: String = "Import Track Definition") async
        -> CircuitRetimer.Problem?
    {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        return await retimer.make(change, name: name, undo: undo)
    }

    func definition(of entry: LogbookEntry) -> TrackDefinition? {
        tracks.definition(id: LogbookFilter.circuitKey(of: entry))
    }

    /// A file from someone else for the circuit `entry` was driven at.
    func file(for entry: LogbookEntry, line: LapLineSpec? = nil, sectors: SectorSpec = SectorSpec()) throws
        -> TrackDefinition
    {
        let circuit = try #require(entry.circuitID)
        return TrackDefinition(
            circuitID: circuit, configuration: entry.configuration, name: "Test", latitude: 50, longitude: 6,
            startFinish: line, sectors: sectors)
    }

    func importing(_ file: TrackDefinition) throws -> CircuitChange {
        try #require(
            CircuitChange.importing(file, over: tracks.definition(id: file.id), title: "Test", fresh: file))
    }

    // MARK: - Import

    @Test func anImportedFileTimesAndSplitsEverySessionInOneStep() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let own = try copy(of: all[0], named: "own") {
            $0.lapTiming = $0.lapTiming?.line.map { .own($0, sectors: SectorSpec()) }
        }
        let plan = NextSessionPlan(experiments: [], fromLap: 3)
        try tracks.remember(plan, id: LogbookFilter.circuitKey(of: own)) { nil }
        let before = try #require(definition(of: own))
        let line = try FileTimingTests.line(at: 60)
        var given = try file(for: own, line: line, sectors: Self.quarters)
        (given.turnNames, given.credit, given.plan) = (
            Self.turns, "Someone", NextSessionPlan(experiments: [], fromLap: 7)
        )
        let heard = Heard()
        let retimer = retimer(heard)
        let change = try importing(given)
        let reach = await retimer.reach(of: change, besides: nil)
        #expect(
            reach.retiming.words(missing: reach.missing)
                == "Times 3 sessions here again and splits 1 more into these sectors; 1 keeps a line of its own.")
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        #expect(try all.allSatisfy { try now($0).lapTiming == .circuit(line, sectors: Self.quarters) })
        #expect(try isSplit(own, into: Self.quarters) && laps(own) == own.laps.map(\.seconds))
        let after = try #require(definition(of: own))
        #expect(after.turnNames == Self.turns && after.credit == "Someone" && after.plan == plan)
        #expect(undo.undoActionName == "Import Track Definition")
        undo.undo()
        await retimer.finished()
        #expect(try (all + [own]).map(now) == all + [own])
        var back = try #require(definition(of: own))
        back.modified = before.modified
        #expect(back == before)
        undo.redo()
        await retimer.finished()
        #expect(try all.allSatisfy { try now($0).lapTiming == .circuit(line, sectors: Self.quarters) })
        #expect(definition(of: own)?.turnNames == Self.turns)
    }

    /// A file whose configuration is written another way is the circuit's all the same: its sessions are found and timed,
    /// and what is kept goes on being called what they call it.
    @Test func aFileSpelledAnotherWayTimesTheSessionsThere() async throws {
        defer { files.forget() }
        let usual = try await sessions(1)[0]
        let club = try copy(of: usual, named: "club") { $0.configuration = "Club Course" }
        let key = LogbookFilter.circuitKey(of: club)
        try tracks.setTiming(line: kept(usual), id: key) { try? file(for: club) }
        let line = try FileTimingTests.line(at: 60)
        var given = try file(for: club, line: line)
        given.configuration = "club-course"
        let url = files.directory.appending(path: "given.onboardtrack")
        try TrackLibrary.write(given, to: url)
        let received = try ReceivedDefinition(from: url).filed(as: [key])
        let change = try importing(received.definition)
        #expect(change.key == key)
        let retimer = retimer()
        #expect(await retimer.reach(of: change, besides: nil).retiming.toTime == [club.id])
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        #expect(try now(club).lapTiming?.line == line && now(usual) == usual)
        #expect(tracks.definition(id: key)?.id == key && tracks.definition(id: key)?.startFinish == line)
    }

    /// Undone in the bar, the menu says what putting it forward again is of: more than a line here.
    @Test func anImportUndoneInTheBarSaysWhatWentBack() async throws {
        defer { files.forget() }
        let entry = try await sessions(3)[0]
        var given = try file(for: entry, line: FileTimingTests.line(at: 60))
        given.turnNames = Self.turns
        let retimer = retimer()
        #expect(await change(retimer, try importing(given)) == nil)
        undo.beginUndoGrouping()
        retimer.undoShown()
        undo.endUndoGrouping()
        #expect(undo.undoActionName == "Put Back Track Definition")
        #expect(definition(of: entry)?.turnNames.isEmpty == true)
        await retimer.finished()
    }

    /// The turns of the file go back only where they are still the file's.
    @Test func turnsNamedSinceAnImportStay() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var given = try file(for: entry)
        given.turnNames = Self.turns
        let heard = Heard()
        let retimer = retimer(heard)
        let change = try importing(given)
        #expect(change.line == nil && change.sectors == nil && !change.changesLine)
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        #expect(heard.turns == [[entry.id]] && definition(of: entry)?.turnNames == Self.turns)
        #expect(kept(entry) == entry.lapTiming?.line && retimer.activity == nil)
        undo.undo()
        #expect(definition(of: entry)?.turnNames.isEmpty == true && heard.turns.count == 2)
        undo.redo()
        #expect(definition(of: entry)?.turnNames == Self.turns)
        var named = try #require(definition(of: entry))
        named.turnNames[0].label = "Mine"
        try tracks.save(named)
        undo.undo()
        #expect(definition(of: entry)?.turnNames.first?.label == "Mine")
        #expect(try now(entry) == entry)
    }

    /// Line, sectors and turns imported and undone, then the line and the sectors changed: the turns come again, the bar
    /// says that no more did, and no session is read for them.
    @Test func ofAnImportOnlyTheTurnsComeAgain() async throws {
        defer { files.forget() }
        let timed = try await sessions(2)
        let own = try copy(of: timed[0], named: "own") {
            $0.lapTiming = $0.lapTiming?.line.map { .own($0, sectors: SectorSpec()) }
        }
        let all = timed + [own]
        var given = try file(for: all[0], line: FileTimingTests.line(at: 60), sectors: Self.quarters)
        given.turnNames = Self.turns
        let retimer = retimer()
        #expect(await change(retimer, try importing(given)) == nil)
        await retimer.finished()
        undo.undo()
        await retimer.finished()
        let since = try FileTimingTests.line(at: 100)
        try tracks.setTiming(line: since, sectors: Self.halves, id: given.id)
        undo.redo()
        #expect(retimer.pending.isEmpty)
        await retimer.finished()
        #expect(
            retimer.activity?.trouble
                == "The circuit's line has been placed elsewhere since, so only the turns were redone.")
        #expect(
            kept(all[0]) == since && keptSectors(all[0]) == Self.halves
                && definition(of: all[0])?.turnNames == Self.turns)
        #expect(try all.map(now) == all)
        undo.undo()
        #expect(definition(of: all[0])?.turnNames.isEmpty == true && retimer.activity == nil)
    }

    /// What is said of a step of turns alone is over once the circuit is given others, and not with another line.
    @Test func aStepOfTurnsIsOverWithOtherTurns() throws {
        defer { files.forget() }
        var turns = CircuitChange(key: "Q1", title: "Test")
        turns.imported = TrackDefinition(circuitID: "Q1", name: "Test", latitude: 50, longitude: 6)
        turns.imported?.turnNames = Self.turns
        let step = step(of: turns)
        #expect(step.isOver(with: turns) && step.keptWords == "turns" && step.backName == "Put Back")
        #expect(try !step.isOver(with: CircuitChange(key: "Q1", title: "Test", line: FileTimingTests.line(at: 60))))
    }

    static func edges(_ longitude: Double) -> TrackEdges {
        func loop(_ offset: Double) -> [GeoPoint] {
            (0..<36).map { step in
                let angle = Double(step) * .pi / 18
                return GeoPoint(
                    latitude: 50 + (0.0016 + offset) * sin(angle), longitude: longitude + (0.0025 + offset) * cos(angle)
                )
            }
        }
        return TrackEdges(
            left: loop(0), right: loop(0.0001), source: .init(kind: .aerialPhoto, detail: "Test"),
            measured: Date(timeIntervalSince1970: 0))
    }

    /// The edges are the file's until they are measured again; those of a file without any are the driver's.
    @Test func edgesMeasuredSinceAnImportStay() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let key = LogbookFilter.circuitKey(of: entry)
        try tracks.setEdges(Self.edges(6), id: key)
        var given = try file(for: entry)
        (given.edges, given.credit) = (Self.edges(6.01), "Someone")
        let retimer = retimer()
        #expect(await change(retimer, try importing(given)) == nil)
        func isThere(_ longitude: Double) -> Bool {
            definition(of: entry)?.edges?.isSamePlaces(as: Self.edges(longitude)) == true
        }
        #expect(isThere(6.01) && definition(of: entry)?.credit == "Someone")
        #expect(CircuitChange.importing(given, over: definition(of: entry), title: "", fresh: given) == nil)
        undo.undo()
        #expect(isThere(6) && definition(of: entry)?.credit == nil)
        undo.redo()
        #expect(isThere(6.01))
        var owed = try #require(definition(of: entry))
        owed.credit = "Me"
        try tracks.save(owed)
        undo.undo()
        #expect(isThere(6) && definition(of: entry)?.credit == "Me", "whose it is was changed since")
        undo.redo()
        var mine = try #require(definition(of: entry))
        (mine.edges, mine.credit) = (Self.edges(6.02), "Me")
        try tracks.save(mine)
        undo.undo()
        #expect(isThere(6.02) && definition(of: entry)?.credit == "Me")
    }

    /// Turns set by hand are the circuit's list of them, which the file says with them.
    @Test func turnsSetByHandComeWithTheFileAndGoBack() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var given = try file(for: entry)
        (given.turnNames, given.turnsSetByHand) = (Self.turns, true)
        let retimer = retimer()
        #expect(await change(retimer, try importing(given)) == nil)
        #expect(definition(of: entry)?.turnsSetByHand == true)
        undo.undo()
        #expect(definition(of: entry)?.turnsSetByHand == false && definition(of: entry)?.turnNames.isEmpty == true)
        var named = try #require(definition(of: entry))
        named.turnNames = [TurnName(label: "Mine", latitude: 50, longitude: 6)]
        try tracks.save(named)
        undo.redo()
        #expect(definition(of: entry)?.turnNames == named.turnNames, "named since, they are not the file's again")
    }

    /// With no session in hand the turns are pinned from one of the circuit's own.
    @Test func goalsStayOnTheirTurnsWhenTheLineComesFromAFile() async throws {
        defer { files.forget() }
        let usual = try await sessions(1)[0]
        let short = try copy(of: usual, named: "short") { $0.configuration = "Short" }
        let line = try FileTimingTests.line(at: 100)
        let (key, its) = (LogbookFilter.circuitKey(of: usual), LogbookFilter.circuitKey(of: short))
        let label = try #require(usual.corners.first?.label)
        let goals = [key, its].map { Goal(circuitKey: $0, target: .cornerTime(label: label, seconds: 6)) }
        let retimer = retimer()
        let pins = await retimer.pins(moving: key, to: line, goals: goals, includingItsOwn: true) { _ in nil }
        #expect(Set(pins.keys) == [key, its])
        #expect(pins[key]?.names.map(\.label) == usual.corners.map(\.label))
        let ofIts = await retimer.pins(moving: its, to: line, goals: goals, includingItsOwn: true) { _ in nil }
        #expect(Array(ofIts.keys) == [its])
    }

    @Test func aFileSaysNothingOfWhatItHasNotOrWhatIsSoAlready() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var kept = try #require(definition(of: entry))
        (kept.turnNames, kept.sectors) = (Self.turns, Self.quarters)
        func importing(_ file: TrackDefinition) -> CircuitChange? {
            .importing(file, over: kept, title: "Test", fresh: file)
        }
        #expect(importing(kept) == nil)
        #expect(try importing(file(for: entry)) == nil, "no line, and sectors that are nobody's choice")
        let line = try FileTimingTests.line(at: 60)
        let lined = try #require(importing(file(for: entry, line: line)))
        #expect(lined.line == line && lined.sectors == SectorSpec() && lined.imported == nil)
        // Nobody chose those, as in every file of an earlier build: the circuit is left with none chosen.
        #expect(lined.removesSectors)
        var chosen = try file(for: entry, line: line)
        chosen.choose(SectorSpec())
        #expect(importing(chosen).map { $0.sectors == SectorSpec() && !$0.removesSectors } == true)
        let silent = CircuitChange.importing(
            try file(for: entry, line: line), saysSectors: false, over: kept, title: "Test", fresh: kept)
        #expect(silent?.line == line && silent?.sectors == nil, "a file with no word of sectors leaves the driver's")
        var counting = try #require(kept.startFinish)
        counting.ignoreFirstCrossings = 2
        #expect(try importing(file(for: entry, line: counting, sectors: Self.quarters))?.line == counting)
    }

    @Test func threeEqualSectorsAreChosenByAFileOnlyWhereSomebodyChoseThem() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let key = LogbookFilter.circuitKey(of: entry)
        let retimer = retimer()
        for isChosen in [false, true] {
            try tracks.setTiming(line: nil, sectors: Self.quarters, id: key)
            var given = try file(for: entry, line: FileTimingTests.line(at: 60))
            if isChosen { given.choose(SectorSpec()) }
            #expect(await change(retimer, try importing(given)) == nil)
            let now = try #require(definition(of: entry))
            #expect(now.sectors == SectorSpec() && now.hasChosenSectors == isChosen)
        }
        // None chosen again, by the circuit's card.
        let kept = try #require(definition(of: entry))
        let removal = try #require(CircuitChange.removing(from: kept, title: "Test"))
        #expect(await change(retimer, removal) == nil)
        #expect(definition(of: entry)?.hasChosenSectors != true)
    }

    @Test func aFileForAPlaceWithNothingKeptBeginsItAndUndoLeavesNothing() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        try tracks.remove(id: LogbookFilter.circuitKey(of: entry))
        var given = try file(for: entry, line: FileTimingTests.line(at: 60))
        given.turnNames = Self.turns
        let retimer = retimer()
        #expect(await change(retimer, try importing(given)) == nil)
        await retimer.finished()
        #expect(kept(entry) == given.startFinish && definition(of: entry)?.turnNames == Self.turns)
        undo.undo()
        #expect(try definition(of: entry) == nil && now(entry) == entry)
    }

    @Test func turnsAloneBeginADefinitionToo() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        try tracks.remove(id: LogbookFilter.circuitKey(of: entry))
        var given = try file(for: entry)
        given.turnNames = Self.turns
        let retimer = retimer()
        #expect(await change(retimer, try importing(given)) == nil)
        #expect(definition(of: entry)?.turnNames == Self.turns)
        undo.undo()
        #expect(definition(of: entry) == nil)
    }

    /// How many first crossings the file's line leaves out is for new sessions: those there keep their own count.
    @Test func theFilesCountOfCrossingsIsKeptAndTimesNothing() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var line = try #require(kept(entry))
        line.ignoreFirstCrossings = 2
        let retimer = retimer()
        let change = try importing(file(for: entry, line: line))
        #expect(await retimer.reach(of: change, besides: nil).retiming.due.isEmpty)
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        #expect(try kept(entry) == line && now(entry) == entry)
    }

    /// Imported while the sessions are read for another line: they are read for the file's, and each step takes back
    /// its own.
    @Test func anImportOvertakesALineBeingReadFor() async throws {
        defer { files.forget() }
        let all = try await sessions(4)
        let (moved, line) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        let retimer = retimer()
        #expect(try await run(retimer, all[0], to: moved) == nil)
        #expect(await change(retimer, try importing(file(for: all[0], line: line))) == nil)
        #expect(retimer.steps.count { !$0.waiting.isEmpty } == 1, "read twice")
        await retimer.finished()
        #expect(try all.allSatisfy { try now($0).lapTiming?.line == line })
        undo.undo()
        await retimer.finished()
        #expect(kept(all[0]) == moved)
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && kept(all[0]) == all[0].lapTiming?.line)
    }

    /// One of an earlier build says nothing of what timed it: that is found out before the line is another.
    @Test func whatTimedAnEarlierBuildsSessionIsNotedFirst() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let old = try copy(of: entry, named: "old") { $0.lapTiming = nil }
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await change(retimer, try importing(file(for: entry, line: line))) == nil)
        await retimer.finished()
        #expect(try now(old).lapTiming?.line == line)
    }

    // MARK: - The app's own, and none

    @Test func theBuiltInLineAndSectorsLeaveTheTurns() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        var mine = try #require(definition(of: all[0]))
        (mine.turnNames, mine.sectors) = (Self.turns, Self.quarters)
        try tracks.save(mine)
        var line = try FileTimingTests.line(at: 60)
        line.ignoreFirstCrossings = 1
        var shipped = try file(for: all[0], line: line)
        shipped.turnNames = [TurnName(label: "Theirs", latitude: 1, longitude: 1)]
        let change = try #require(CircuitChange.usingBuiltIn(shipped, over: mine, title: "Test"))
        let retimer = retimer()
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        let now = try #require(definition(of: all[0]))
        #expect(now.startFinish == line && now.sectors == SectorSpec() && now.turnNames == Self.turns)
        #expect(try all.allSatisfy { try self.now($0).lapTiming?.line?.isSameLine(as: line) == true })
        #expect(CircuitChange.usingBuiltIn(shipped, over: now, title: "Test") == nil)
    }

    /// The sessions the line timed keep their laps and say what timed them; the sectors are three equal parts again.
    @Test func aLineTakenAwayLeavesTheLapsItGave() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        #expect(await split(retimer, all[0], into: Self.quarters) == nil)
        await retimer.finished()
        let before = try all.map(now)
        let mine = try #require(definition(of: all[0]))
        let change = try #require(CircuitChange.removing(from: mine, title: "Test"))
        let reach = await retimer.reach(of: change, besides: nil)
        #expect(reach.retiming.words(missing: reach.missing) == "Splits 2 sessions here into these sectors.")
        #expect(await self.change(retimer, change, name: "Remove Start/Finish and Sectors") == nil)
        await retimer.finished()
        #expect(definition(of: all[0]) == nil && offered(by: retimer).isEmpty)
        for (entry, was) in zip(all, before) {
            #expect(try laps(entry) == was.laps.map(\.seconds) && isSplit(entry, into: SectorSpec()))
            #expect(try now(entry).lapTiming?.line == was.lapTiming?.line)
        }
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == before && kept(all[0]) == before[0].lapTiming?.line)
        #expect(keptSectors(all[0]) == Self.quarters)
        undo.redo()
        await retimer.finished()
        #expect(try definition(of: all[0]) == nil && all.allSatisfy { try isSplit($0, into: SectorSpec()) })
    }

    /// Taken away, and since then given a line again, or other sectors: those stay, whichever way it goes.
    @Test func whatACircuitWasGivenSinceItsLineWasTakenAwayStays() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let key = LogbookFilter.circuitKey(of: entry)
        try tracks.setTiming(sectors: Self.quarters, id: key)
        let mine = try #require(definition(of: entry))
        let change = try #require(CircuitChange.removing(from: mine, title: "Test"))
        let retimer = retimer()
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        undo.undo()
        await retimer.finished()
        try tracks.setTiming(sectors: Self.halves, id: key)
        undo.redo()
        await retimer.finished()
        #expect(kept(entry) == nil && keptSectors(entry) == Self.halves)
        let line = try FileTimingTests.line(at: 60)
        try tracks.setTiming(line: line, id: key) { try? file(for: entry) }
        undo.undo()
        await retimer.finished()
        #expect(kept(entry) == line && keptSectors(entry) == Self.halves)
    }

    /// A configuration whose own line is taken away goes by the usual layout's, and its sessions are timed by that.
    @Test func aConfigurationsLineTakenAwayLeavesItTheUsualLayouts() async throws {
        defer { files.forget() }
        let usual = try await sessions(1)[0]
        let own = try FileTimingTests.line(at: 60)
        let short = try copy(of: usual, named: "short") {
            ($0.configuration, $0.lapTiming) = ("Short", .circuit(own, configuration: "Short", sectors: SectorSpec()))
        }
        try tracks.setTiming(line: own, id: LogbookFilter.circuitKey(of: short)) { try? file(for: short) }
        let mine = try #require(definition(of: short))
        let change = try #require(CircuitChange.removing(from: mine, title: "Test"))
        let retimer = retimer()
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        #expect(try definition(of: short) == nil && now(usual) == usual)
        #expect(try now(short).lapTiming == .circuit(#require(kept(usual)), sectors: SectorSpec()))
        undo.undo()
        await retimer.finished()
        #expect(try now(short) == short && kept(short) == own)
    }

    @Test func nothingIsReadForADefinitionThatCouldNotBeKept() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        var given = try file(for: all[0], line: FileTimingTests.line(at: 60))
        given.turnNames = Self.turns
        let change = try importing(given)
        try await locked(files.directory.appending(path: "Tracks")) {
            #expect(await self.change(retimer, change) == .notKept("line and turns"))
        }
        await retimer.finished()
        #expect(try all.map(now) == all && definition(of: all[0])?.turnNames.isEmpty == true)
    }
}
