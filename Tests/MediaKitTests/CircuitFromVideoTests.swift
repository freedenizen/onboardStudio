import Foundation
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// A circuit saved, imported and put back from a video (#934): what of it changes, what is said, and its Undo.
extension CircuitRetimerTests {
    private func saving(_ settings: DataInputSettings, at entry: LogbookEntry) throws -> CircuitSaving {
        let circuit = try #require(entry.circuitID.flatMap(CircuitCatalog.circuit(id:)))
        let fresh = TrackDefinition(beginning: circuit, configuration: entry.configuration)
        return CircuitSaving(settings, over: definition(of: entry), title: "Test", fresh: fresh)
    }

    private func question(_ saving: CircuitSaving) throws -> CircuitQuestion {
        guard case .question(let question) = saving else { throw CocoaError(.featureUnsupported) }
        return question
    }

    private func words(_ saving: CircuitSaving) -> String? {
        if case .nothing(let words) = saving { words } else { nil }
    }

    private func make(_ question: CircuitQuestion, _ retimer: CircuitRetimer, undo: UndoManager? = nil) async
        -> CircuitRetimer.Problem?
    {
        await retimer.make(
            question.change, name: question.name, undo: undo, from: .init(words: question.doneFromVideo))
    }

    // MARK: - Save

    /// The sessions are timed again, and what the video does not have of the circuit stays.
    @Test func savingFromAVideoTimesTheSessionsAndKeepsTheRest() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let key = LogbookFilter.circuitKey(of: all[0])
        let plan = NextSessionPlan(experiments: [], fromLap: 3)
        try tracks.remember(plan, id: key) { nil }
        try tracks.setEdges(Self.edges(6), id: key)
        try tracks.pinTurns(Self.turns, id: key)
        try tracks.setTiming(sectors: Self.quarters, id: key)
        let line = try FileTimingTests.line(at: 60)
        let question = try question(saving(DataInputSettings(lapLine: line), at: all[0]))
        #expect(question.change.parts == .line && question.title == "Save these for Test?")
        #expect(question.done == "Saved the start/finish for Test.")
        let retimer = retimer()
        let reach = await retimer.reach(of: question.change, besides: nil)
        #expect(reach.retiming.words() == "Times 2 sessions here again.")
        #expect(await make(question, retimer) == nil)
        await retimer.finished()
        #expect(try all.allSatisfy { try now($0).lapTiming?.line == line })
        let kept = try #require(definition(of: all[0]))
        #expect(kept.turnNames == Self.turns && kept.plan == plan && kept.edges != nil && kept.sectors == Self.quarters)
        #expect(retimer.activity?.summary.hasPrefix("Saved the start/finish for Test from a video. 2 sess") == true)
    }

    @Test func savingWhatTheCircuitHasOrNothingAtAllIsSaid() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let same = DataInputSettings(lapLine: kept(entry))
        #expect(words(try saving(same, at: entry)) == "Test has these already.")
        #expect(
            words(try saving(DataInputSettings(), at: entry))
                == "No start/finish, sectors or turn names are set here, so there is nothing to save for Test.")
        // Three equal parts do not say that they were chosen: gates that the circuit has stay.
        try tracks.setTiming(sectors: Self.quarters, id: LogbookFilter.circuitKey(of: entry))
        #expect(words(try saving(same, at: entry)) == "Test has these already.")
        var split = same
        split.sectors = Self.halves
        #expect(try question(saving(split, at: entry)).change.parts == .sectors)
    }

    /// The start of runs is no start/finish line of the circuit.
    @Test func runsSaveTheirTurnsAlone() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var runs = DataInputSettings(
            lapLine: try FileTimingTests.line(at: 60), runFinishLine: try FileTimingTests.line(at: 160))
        runs.sectors = Self.halves
        #expect(words(try saving(runs, at: entry))?.hasPrefix("A start and a finish are kept with the session") == true)
        runs.turnNames = Self.turns
        let question = try question(saving(runs, at: entry))
        #expect(
            question.change.parts == .turns
                && question.done
                    == "Saved the turn names for Test. Videos that follow this circuit have the new names."
        )
        let retimer = retimer()
        #expect(await retimer.reach(of: question.change, besides: nil).retiming.due.isEmpty, "not asked about")
        #expect(await make(question, retimer) == nil)
        #expect(try definition(of: entry)?.turnNames == Self.turns && now(entry) == entry)
        #expect(retimer.activity?.summary == "Saved the turn names for Test from a video.")
    }

    /// A video of the session has the line by following it; its own settings are not written to.
    @Test func aVideoThatFollowsHasWhatAnotherSaved() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var settings = DataInputSettings()
        (settings.logbookEntryID, settings.followsLogbookLaps) = (entry.id, true)
        let follower = Input(label: "f", source: MediaReference(path: entry.file.path), kind: .data(settings))
        settings.followsLogbookLaps = false
        let own = Input(label: "o", source: MediaReference(path: entry.file.path), kind: .data(settings))
        var project = Project(inputs: [follower, own])
        func follow() -> [InputID] {
            project.followLaps { id in
                logbook.entry(id: id).flatMap { SessionLapSetup(of: $0, definition: definition(of: $0)) }
            }.map(\.input)
        }
        _ = follow()
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await make(try question(saving(DataInputSettings(lapLine: line), at: entry)), retimer) == nil)
        await retimer.finished()
        let changed = follow()
        #expect(changed == [follower.id] && project.input(follower.id)?.dataSettings?.lapLine == line)
        #expect(project.input(own.id)?.dataSettings == settings)
    }

    /// A session nothing timed is one of those the line is for.
    @Test func savingTimesASessionThatNothingTimed() async throws {
        defer { files.forget() }
        try files.save(line: nil)
        let entry = try await files.add(files.lapless())
        try #require(entry.isUntimed)
        let line = try FileTimingTests.line(at: 20)
        let retimer = retimer()
        let question = try question(saving(DataInputSettings(lapLine: line), at: entry))
        #expect(await retimer.reach(of: question.change, besides: nil).retiming.untimed == [entry.id])
        #expect(await make(question, retimer) == nil)
        await retimer.finished()
        #expect(try now(entry).lapTiming?.source == .circuit && now(entry).completeLapCount > 0)
    }

    @Test func nothingChangesWhereTheCircuitCannotBeWritten() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let question = try question(saving(DataInputSettings(lapLine: try FileTimingTests.line(at: 60)), at: entry))
        let before = definition(of: entry)
        let folder = tracks.directory.path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        let retimer = retimer()
        #expect(await make(question, retimer) == .notKept("line"))
        #expect(try definition(of: entry) == before && now(entry) == entry && retimer.activity == nil)
        retimer.giveUndo(to: undo)
        #expect(!undo.canUndo)
    }

    /// One that is there and cannot be read may hold a plan and turns: it is left as it is.
    @Test func aDefinitionThatCannotBeReadIsNotWrittenOver() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let question = try question(saving(DataInputSettings(lapLine: try FileTimingTests.line(at: 60)), at: entry))
        let kept = try #require(
            FileManager.default.contentsOfDirectory(at: tracks.directory, includingPropertiesForKeys: nil).first)
        let broken = Data("{ not a definition".utf8)
        try broken.write(to: kept)
        let retimer = retimer()
        #expect(await make(question, retimer) != nil)
        #expect(try Data(contentsOf: kept) == broken && now(entry) == entry && retimer.activity == nil)
    }

    // MARK: - Undo, with the Logbook closed

    /// Steps made while there was no window are each one of its Undo when it opens, in their order.
    @Test func undoWaitsForTheLogbooksWindow() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let first = definition(of: entry)?.startFinish
        let line = try FileTimingTests.line(at: 60)
        var names = DataInputSettings()
        names.turnNames = Self.turns
        let retimer = retimer()
        #expect(await make(try question(saving(DataInputSettings(lapLine: line), at: entry)), retimer) == nil)
        await retimer.finished()
        #expect(await make(try question(saving(names, at: entry)), retimer) == nil)
        let window = UndoManager()
        retimer.giveUndo(to: window)
        #expect(window.groupsByEvent && window.undoActionName == "Save Start/Finish, Sectors and Turns")
        window.undo()
        #expect(definition(of: entry)?.turnNames.isEmpty == true && definition(of: entry)?.startFinish == line)
        window.undo()
        await retimer.finished()
        #expect(try definition(of: entry)?.startFinish == first && now(entry).lapTiming == entry.lapTiming)
        #expect(!window.canUndo && window.canRedo)
        window.redo()
        await retimer.finished()
        #expect(definition(of: entry)?.startFinish == line)
    }

    /// Undone in the bar before that, the menu puts it forward again.
    @Test func whatTheBarUndidIsPutBackFromTheWindowThatOpens() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await make(try question(saving(DataInputSettings(lapLine: line), at: entry)), retimer) == nil)
        await retimer.finished()
        #expect(retimer.activity?.canUndo == true)
        retimer.undoShown()
        #expect(try now(entry).lapTiming == entry.lapTiming && retimer.activity == nil)
        retimer.giveUndo(to: undo)
        #expect(undo.undoActionName.hasPrefix("Put Back"))
        undo.undo()
        await retimer.finished()
        #expect(definition(of: entry)?.startFinish == line)
    }

    // MARK: - Import

    private func received(_ definition: TrackDefinition, _ edit: (inout [String: Any]) -> Void = { _ in }) throws
        -> ReceivedDefinition
    {
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let url = files.directory.appending(path: "given.onboardtrack")
        try TrackLibrary.write(definition, to: url)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        edit(&json)
        return try ReceivedDefinition(JSONSerialization.data(withJSONObject: json))
    }

    private func importing(_ received: ReceivedDefinition, at key: String?) -> CircuitImport {
        CircuitImport(received, named: "given", at: key, kept: tracks.definition(id:))
    }

    @Test func aFileThatCannotBeTakenIsRefused() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let key = LogbookFilter.circuitKey(of: entry)
        let much = try file(for: entry, sectors: SectorSpec(mode: .equalDistance, count: 13))
        guard case .refused(let words) = importing(try received(much), at: key) else {
            Issue.record("13 sectors were taken")
            return
        }
        #expect(words == "given asks for 13 sectors, and a lap can have 12 at most, so nothing was imported.")
        var unknown = try file(for: entry)
        unknown.circuitID = nil
        guard case .unknownPlace("Test") = importing(try received(unknown), at: key) else {
            Issue.record("A place the app does not know was given a circuit")
            return
        }
        guard case .nothingNew(let same) = importing(try received(file(for: entry, line: kept(entry))), at: key) else {
            Issue.record("What the circuit has was imported again")
            return
        }
        #expect(same.hasSuffix("has all that is in the file already."))
    }

    @Test func aFileForAnotherCircuitIsAskedAboutAndUnsoundEdgesAreSaid() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var given = try file(for: entry, line: FileTimingTests.line(at: 60))
        given.edges = Self.edges(6)
        let odd = try received(given) { $0["edges"] = ["left": "nonsense"] }
        guard case .question(let here, isElsewhere: false) = importing(odd, at: LogbookFilter.circuitKey(of: entry))
        else {
            Issue.record("Not for here")
            return
        }
        #expect(here.kind == .change && here.change.parts == .line)
        #expect(here.done.hasSuffix("The edges in the file cannot be a circuit's, and are left out."))
        for key in ["Q1", nil] {
            guard case .question(let question, isElsewhere: true) = importing(odd, at: key) else {
                Issue.record("Not for elsewhere")
                return
            }
            #expect(question.kind.isAlwaysAsked && question.title.hasPrefix("This file is for "))
        }
    }

    /// A file that brings a line and turns, and no edges, says nothing of them.
    @Test func aFileWithNoEdgesLeavesTheDrivers() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        try tracks.setEdges(Self.edges(6), id: LogbookFilter.circuitKey(of: entry))
        var given = try file(for: entry, line: FileTimingTests.line(at: 60))
        given.turnNames = Self.turns
        let change = try importing(given)
        #expect(change.changesLine && change.changesTurns && !change.changesEdges)
        let retimer = retimer()
        #expect(await self.change(retimer, change) == nil)
        await retimer.finished()
        let kept = try #require(definition(of: entry))
        #expect(kept.startFinish == given.startFinish && kept.turnNames == Self.turns)
        #expect(kept.edges?.isSamePlaces(as: Self.edges(6)) == true)
    }

    // MARK: - Going back

    @Test func goingBackTakesTheLineAndTheSectorsAlone() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let key = LogbookFilter.circuitKey(of: entry)
        try tracks.pinTurns(Self.turns, id: key)
        let question = try #require(
            CircuitQuestion.resetting(key, title: "Test", kept: definition(of: entry), shipped: nil) { nil })
        #expect(question.kind == .removal && question.name == "Remove Start/Finish and Sectors")
        let retimer = retimer()
        #expect(await make(question, retimer) == nil)
        await retimer.finished()
        #expect(definition(of: entry)?.startFinish == nil && definition(of: entry)?.turnNames == Self.turns)
        #expect(try now(entry).laps == entry.laps)
        #expect(
            CircuitQuestion.resetting(key, title: "Test", kept: definition(of: entry), shipped: nil) { nil } == nil)
        // A configuration goes by the usual layout's then.
        let line = try FileTimingTests.line(at: 60)
        var club = try file(for: entry, line: line)
        club.configuration = "Club"
        let its = CircuitQuestion.resetting(club.id, title: "Test — Club", kept: club, shipped: nil) { line }
        #expect(its?.line == line && its?.words.contains("usual layout's line") == true)
    }
}
