import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// Runs are set in the video and kept on the session (#934): which of the two is behind.
@Suite("The start and finish of runs, in a video and in the Logbook (#934)")
struct RunAgreementsTests {
    static let line = LapLineSpec(latitude: 10, longitude: 20)
    static let runs = RunLines(start: line, finish: LapLineSpec(latitude: 10.01, longitude: 20))
    static let moved = RunLines(start: line, finish: LapLineSpec(latitude: 10.02, longitude: 20))
    let id = InputID()

    /// A session of the Logbook between `runs`, or timed by its file.
    static func session(_ runs: RunLines?) -> LogbookEntry {
        VideoLapFollowingTests.entry(runs == nil ? .file() : nil, runs: runs)
    }

    @Test func aVideoJustOpenedTakesTheLogbooks() {
        let agreements = RunAgreements()
        #expect(agreements.step(of: id, video: nil, session: Self.session(Self.runs)) == .take)
        #expect(agreements.step(of: id, video: Self.moved, session: Self.session(Self.runs)) == .take)
        #expect(agreements.step(of: id, video: Self.runs, session: Self.session(Self.runs)) == .none)
        #expect(agreements.step(of: id, video: nil, session: Self.session(nil)) == .none)
    }

    @Test func onlyWhatWasChangedInTheVideoSinceGoesToTheLogbook() {
        var agreements = RunAgreements()
        agreements.agree(on: Self.runs, of: id)
        #expect(agreements.step(of: id, video: Self.moved, session: Self.session(Self.runs)) == .write)
        #expect(agreements.step(of: id, video: nil, session: Self.session(Self.runs)) == .write, "back to laps")
        #expect(agreements.step(of: id, video: Self.runs, session: Self.session(Self.moved)) == .take)
        #expect(agreements.step(of: id, video: Self.runs, session: Self.session(nil)) == .take)
        // Timed in laps is something to agree on too.
        agreements.agree(on: nil, of: id)
        #expect(agreements.step(of: id, video: Self.runs, session: Self.session(nil)) == .write)
        #expect(agreements.step(of: id, video: nil, session: Self.session(Self.runs)) == .take)
    }

    @Test func anotherFileInItsPlaceHasAgreedOnNothing() {
        var agreements = RunAgreements()
        agreements.agree(on: nil, of: id)
        agreements.forget(id)
        #expect(agreements.step(of: id, video: Self.runs, session: Self.session(nil)) == .take)
    }

    @Test func changedInBothTheVideoOnScreenHasItsWay() {
        var agreements = RunAgreements()
        agreements.agree(on: nil, of: id)
        #expect(agreements.step(of: id, video: Self.moved, session: Self.session(Self.runs)) == .write)
    }

    /// The entry says whether something times it, and not what can be made of its circuit just now.
    @Test func onlyASessionNothingTimesHasTheVideosUnasked() {
        let agreements = RunAgreements()
        let untimed = VideoLapFollowingTests.entry(nil)
        #expect(agreements.step(of: id, video: Self.runs, session: untimed) == .write)
        #expect(agreements.step(of: id, video: nil, session: untimed) == .none)
        let session = Self.session(Self.runs)
        #expect(SessionLapSetup(of: session) { _ in throw CocoaError(.fileReadCorruptFile) } == nil)
        #expect(agreements.step(of: id, video: Self.moved, session: session) == .take)
    }

    // MARK: - Undo

    /// A project whose file follows `session` between `runs`.
    func project(_ runs: RunLines?, of session: UUID) -> Project {
        var settings = DataInputSettings()
        (settings.logbookEntryID, settings.followsLogbookLaps) = (session, true)
        (settings.lapLine, settings.runFinishLine) = (runs?.start, runs?.finish)
        return Project(inputs: [
            Input(id: id, label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
        ])
    }

    /// A step from before the video took the session's lines brings back the ones it had, which nobody placed.
    @Test(arguments: [runs, nil])
    func anUndoOfAnOlderStepDoesNotWriteOldLinesToTheSession(old: RunLines?) {
        let session = UUID()
        var (agreements, taken) = (RunAgreements(), TakenRunLines())
        agreements.agree(on: old, of: id)
        let (before, after) = (project(old, of: session), project(Self.moved, of: session))
        taken.record(from: before, to: after, at: 5)
        agreements.agree(on: Self.moved, of: id)
        let logbook = Self.session(Self.moved)
        #expect(agreements.step(of: id, video: old, session: logbook) == .write, "as a change made here")
        for (id, lines) in taken.outOfDate(in: before, from: 4) { agreements.agree(on: lines, of: id) }
        #expect(agreements.step(of: id, video: old, session: logbook) == .take)
    }

    @Test func anUndoOfALineMovedSinceIsAChangeMadeHere() {
        let session = UUID()
        var taken = TakenRunLines()
        let (before, after) = (project(Self.runs, of: session), project(Self.moved, of: session))
        taken.record(from: before, to: after, at: 5)
        #expect(taken.outOfDate(in: after, from: 6).isEmpty)
        // Nor of a file that is another session's in the step, or that follows nothing there.
        #expect(taken.outOfDate(in: project(Self.runs, of: UUID()), from: 4).isEmpty)
        var alone = before
        alone.inputs[0].changeDataSettings { $0.followsLogbookLaps = false }
        #expect(taken.outOfDate(in: alone, from: 4).isEmpty)
        // One that took other things than its lines has nothing to take again.
        var plain = TakenRunLines()
        plain.record(from: before, to: before, at: 5)
        #expect(plain.outOfDate(in: before, from: 4).isEmpty)
    }

    // MARK: - Following

    /// Their course is laid out at a venue: the circuit's edges are not taken for them, and those there are stay.
    @Test func runsTakeNoEdgesOfTheCircuit() throws {
        var definition = VideoLapFollowingTests.definition(["1"])
        definition.edges = TrackRoadModelTests.edges
        let session = UUID()
        var project = project(nil, of: session)
        let laps = try #require(SessionLapSetup(of: Self.session(nil), definition: definition))
        _ = project.followLaps { _ in laps }
        #expect(project.dataInputs[0].dataSettings?.trackEdges == TrackRoadModelTests.edges)
        definition.edges = nil
        let runs = try #require(SessionLapSetup(of: Self.session(Self.runs), definition: definition))
        #expect(project.followLaps { _ in runs }.first?.parts.contains(.edges) == false)
        #expect(project.dataInputs[0].dataSettings?.trackEdges == TrackRoadModelTests.edges)
    }

    @Test func aFileWithLinesStillToGoToTheLogbookDoesNotTakeThem() {
        let session = UUID()
        var settings = DataInputSettings()
        (settings.logbookEntryID, settings.followsLogbookLaps) = (session, true)
        (settings.lapLine, settings.runFinishLine) = (Self.moved.start, Self.moved.finish)
        let input = Input(id: id, label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
        var project = Project(inputs: [input])
        var entry = VideoLapFollowingTests.entry(nil, runs: Self.runs)
        entry.id = session
        let setup = SessionLapSetup(of: entry, definition: nil)
        #expect(project.followLaps(changedHere: [id]) { _ in setup }.isEmpty)
        #expect(RunLines(project.dataInputs[0].dataSettings ?? settings) == Self.moved)
        #expect(project.followLaps { _ in setup }.map(\.parts).first?.contains(.laps) == true)
        #expect(RunLines(project.dataInputs[0].dataSettings ?? settings) == Self.runs)
    }
}
