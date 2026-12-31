import AppKit
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

// What the Coaching window reads, and where what is chosen in it goes (#937).
extension VideoComparisonTests {
    private func manager() -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        return undo
    }

    private func step(_ undo: UndoManager, _ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    /// `body` with `editor` as the video in front.
    private func inFront(_ editor: EditorModel, _ body: () throws -> Void) rethrows {
        let (videos, target) = (ActiveEditor.shared, CoachingTarget.shared)
        let before = videos.editor
        videos.editor = editor
        target.showFrontProject()
        defer { videos.editor = before }
        try body()
    }

    private func video(of entry: LogbookEntry) async throws -> EditorModel {
        try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
    }

    /// Beside a video of a session, the window reads the session and what is kept with it. A choice is the session's,
    /// and a step of the window's Undo; the video has neither the one nor the other.
    @Test func coachingBesideAVideoIsTheSessions() async throws {
        let entry = try session(Self.kept())
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let undo = manager()
        try inFront(editor) {
            let source = CoachingTarget.shared.source(beside: editor)
            #expect(source is LogbookCoachingSource && CoachingTarget.shared.source(beside: editor) === source)
            #expect(source.settings == entry.coaching && source.ownVideo == nil)
            // The picture and the playhead are the video's.
            #expect(source.editor === editor && source.inputInVideo?.id == editor.project.dataInputs.first?.id)

            let before = editor.project
            var chosen = try #require(source.settings)
            chosen.lap = 3
            chosen.traffic = [TrafficSpan(start: 10, end: 12)]
            step(undo) { source.setSettings(chosen, undoName: "Change Coaching Lap", undo: undo) }
            @MainActor func kept() -> LogbookEntry? { AppLogbook.shared.entry(id: entry.id) }
            #expect(kept()?.coaching == chosen && source.settings == chosen && editor.project == before)
            #expect(undo.undoMenuItemTitle == "Undo Change Coaching Lap")

            // What the Logbook's window changes meanwhile is not taken back with it.
            var renamed = try #require(kept())
            renamed.car = "Blue"
            LogbookModel.shared.save(renamed)
            undo.undo()
            #expect(kept()?.coaching == entry.coaching && kept()?.car == "Blue")
            #expect(source.settings == entry.coaching)
            undo.redo()
            #expect(kept()?.coaching == chosen && source.settings == chosen)
            // The same chosen again is no step.
            let title = undo.undoMenuItemTitle
            undo.removeAllActions()
            source.setSettings(chosen, undoName: "Change Coaching Lap", undo: undo)
            #expect(!undo.canUndo && title == "Undo Change Coaching Lap")
        }
    }

    /// Once its laps are others, their numbers are not put back.
    @Test func undoPutsNoNumbersOfLapsBackThatAreOthersNow() throws {
        let entry = try session(Self.kept())
        defer { leaveNothing(entry) }
        let undo = manager()
        var chosen = try #require(entry.coaching)
        chosen.lap = 3
        step(undo) { LogbookModel.shared.saveCoaching(chosen, of: entry, name: "Change Coaching Lap", undo: undo) }
        var timed = try #require(LogbookModel.shared.entry(id: entry.id))
        timed.lapTiming = nil
        timed.laps = Array(timed.laps.dropLast())
        try AppLogbook.shared.save(timed)
        LogbookModel.shared.reload()
        undo.undo()
        #expect(LogbookModel.shared.entry(id: entry.id)?.coaching == chosen)
    }

    /// A data file the Logbook has no session of is coached as it was: the video keeps what is chosen. So is one that
    /// was relinked to another file than its session's, whose picture that would not be.
    @Test func withNoSessionTheVideoKeepsTheChoices() async throws {
        let entry = try session(nil)
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let input = try #require(editor.project.dataInputs.first)
        group(editor) {
            editor.updateInput(input.id, name: "Relink") { $0.changeDataSettings { $0.mappingDetached = true } }
        }
        inFront(editor) { #expect(CoachingTarget.shared.source(beside: editor) is ProjectCoachingSource) }
        editor.undoManager?.undo()
        editor.syncFromDocument()
        inFront(editor) { #expect(CoachingTarget.shared.source(beside: editor) is LogbookCoachingSource) }

        try AppLogbook.shared.remove(id: entry.id)
        LogbookModel.shared.reload()
        inFront(editor) {
            let source = CoachingTarget.shared.source(beside: editor)
            #expect(source.ownVideo === editor && source.editor === editor)
            let chosen = CoachingSettings(dataInputID: input.id, lap: 3)
            group(editor) { source.setSettings(chosen, undoName: "Change Coaching Lap", undo: nil) }
            #expect(editor.project.coaching == chosen)
            #expect(editor.undoManager?.undoMenuItemTitle == "Undo Change Coaching Lap")
        }
    }

    /// A corner marked on the session is marked in the video that reads its marks, without being kept there.
    @Test func trafficMarkedOnTheSessionReachesTheVideo() async throws {
        let entry = try session(nil)
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let input = try #require(editor.project.dataInputs.first)
        let undo = manager()
        let before = editor.project
        let marks = [TrafficSpan(start: 10, end: 12)]
        #expect(editor.sessions[input.id]?.traffic.isEmpty == true && editor.trafficDue[input.id]?.isEmpty == true)
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: marks)
        step(undo) { LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: undo) }
        #expect(editor.trafficDue == [input.id: marks])
        editor.logbookTrafficChanged()
        try await wait("the marks did not arrive") { editor.sessions[input.id]?.traffic == marks }
        #expect(editor.project == before)
        undo.undo()
        editor.logbookTrafficChanged()
        try await wait("the marks did not go") { editor.sessions[input.id]?.traffic.isEmpty == true }
    }

    /// Laps are found in the video by when they were driven, not by their numbers.
    @Test func aLapOfTheSessionIsFoundInAVideoWithLapsOfItsOwn() {
        let session = Lap(number: 3, start: 100, end: 190, isComplete: true)
        let own = [
            Lap(number: 1, start: 12, end: 99.9, isComplete: true),
            Lap(number: 2, start: 100.1, end: 190.1, isComplete: true),
        ]
        #expect(LogbookCoachingSource.lap(as: session, in: own)?.number == 2)
        #expect(
            LogbookCoachingSource.lap(as: session, in: [Lap(number: 3, start: 100, end: 160, isComplete: true)]) == nil)
        #expect(
            LogbookCoachingSource.lap(as: session, in: [Lap(number: 3, start: 100, end: nil, isComplete: true)]) == nil)
    }
}
