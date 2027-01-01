import AppKit
import MediaKit
import ProjectModel
import SwiftUI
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

    /// The laps of `editor`'s file in its picture, with `objects` drawn over it.
    private func film(_ editor: EditorModel, _ objects: [DisplayObject] = []) async throws {
        let clip = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/test-3s.mp4")
        group(editor) {
            editor.edit("Add Clip") {
                $0.inputs.append(
                    Input(label: "clip", source: MediaReference(path: clip.path), kind: .video(VideoInputSettings())))
                $0.settings.duration = 170
                $0.displayObjects += objects
            }
        }
        try await wait("the laps are not all in the video") { editor.duration > 160 && editor.compileReads == nil }
    }

    /// The bends of lap 2 left out as traffic by what the video was last drawn with.
    private func leftOut(_ editor: EditorModel, _ input: InputID) -> Int? {
        editor.loaded?.coaching[input]?.analyses[2]?.corners.filter { $0.traffic != nil }.count
    }

    /// A corner marked on the session is left out in the open video, which `LogbookFollower` has it take: in what its
    /// callouts are read from, and as a copy in its file. It is no step of the video's Undo.
    @Test func trafficMarkedOnTheSessionReachesTheVideo() async throws {
        let entry = try session(nil)
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let input = try #require(editor.project.dataInputs.first)
        let callout = DisplayObject.makeDefault(
            kind: .cornerCallout(CornerCalloutParams()), inputID: input.id, placedIn: editor.project)
        try await film(editor, [callout])
        let (steps, undo) = (editor.document.undoSteps, manager())
        // With the app's own event loop, in whose turns SwiftUI looks at a view again. The field is the stage's.
        let window = try await FieldStage(
            VStack {
                TextField("", text: .constant(""))
                LogbookFollower(editor: editor)
            }, undo: UndoManager())
        defer { window.close() }
        #expect(leftOut(editor, input.id) == 0 && editor.trafficDue == [input.id: []])

        let lap = try #require(editor.loaded?.coaching[input.id]?.analyses[2])
        let times = lap.sessionTimes(of: lap.corners[0])
        let marks = [TrafficSpan(start: times.lowerBound, end: times.upperBound)]
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: marks)
        step(undo) { LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: undo) }
        try await wait("the mark did not arrive") { leftOut(editor, input.id) == 1 }
        #expect(editor.document.project.traffic(for: input.id) == marks && editor.document.undoSteps == steps)
        undo.undo()
        try await wait("the mark did not go") { leftOut(editor, input.id) == 0 }
        #expect(editor.document.project.traffic(for: input.id).isEmpty && editor.document.undoSteps == steps)
    }

    /// A mark taken back while the picture is being made with it does not stay in it.
    @Test func aMarkTakenBackAtOnceIsNotLeftInThePicture() async throws {
        let entry = try session(nil)
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let input = try #require(editor.project.dataInputs.first)
        let undo = manager()
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: [TrafficSpan(start: 10, end: 12)])
        step(undo) { LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: undo) }
        editor.logbookTrafficChanged()
        #expect(editor.compileReads != nil, "the picture is being made")
        undo.undo()
        editor.logbookTrafficChanged()
        try await wait("still compiling") { editor.compileReads == nil }
        #expect(editor.sessions[input.id]?.traffic.isEmpty == true)
        #expect(editor.document.project.traffic(for: input.id).isEmpty)
    }

    /// A lap left out of a relinked file is the video's: the session the file was before has other laps.
    @Test func lapsLeftOutOfARelinkedFileAreNotTheSessions() async throws {
        var entry = try session(nil)
        defer { leaveNothing(entry) }
        entry.lapMarks = [LapMark(time: 0, reason: .offTrack)]
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        let editor = try await video(of: entry)
        let input = try #require(editor.project.dataInputs.first)
        group(editor) {
            editor.updateInput(input.id, name: "Relink") { $0.changeDataSettings { $0.mappingDetached = true } }
        }
        let source = ProjectCoachingSource(editor: editor)
        #expect(source.lapMarks.isEmpty)
        let lap = try #require(source.session?.laps.first { $0.number == 2 })
        let undo = manager()
        editor.undoManager?.beginUndoGrouping()
        await source.markLap(lap, as: .traffic, undo: undo)
        editor.undoManager?.endUndoGrouping()
        #expect(source.lapMarks.count == 1 && editor.project.coaching?.lapMarks.count == 1 && !undo.canUndo)
        #expect(AppLogbook.shared.entry(id: entry.id)?.lapMarks == entry.lapMarks)
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(source.lapMarks.isEmpty)
    }

    /// Show Me beside a video with data alone moves nothing (#1080): the corner says so, and the traffic question does
    /// not speak of a clip.
    @Test func aVideoWithNoClipIsSaidToHaveNone() async throws {
        let entry = try session(nil)
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let source = ProjectCoachingSource(editor: editor)
        #expect(source.videoWithoutClip === editor && !source.hasClip)
        group(editor) {
            editor.edit("Add Clip") {
                $0.inputs.append(
                    Input(label: "clip", source: MediaReference(path: "/v/clip.mp4"), kind: .video(.init())))
            }
        }
        #expect(source.videoWithoutClip == nil && source.hasClip)
        #expect(TrafficSuggestionNote.advice(hasClip: true).hasPrefix("If the clip shows a car in the way, mark it"))
        #expect(!TrafficSuggestionNote.advice(hasClip: false).contains("clip"))
    }

    /// The window's Undo has the steps of what it shows, also where its undo manager outlives its closing.
    @Test func theWindowsUndoGoesWithTheSessionItIsOf() {
        let (target, undo) = (CoachingTarget(), manager())
        func steps(of source: String?) -> Bool {
            target.keepUndo(undo, of: source)
            return undo.canUndo
        }
        target.keepUndo(nil, of: "a")
        _ = steps(of: "a")
        step(undo) { undo.registerUndo(withTarget: target) { _ in } }
        #expect(steps(of: "a"), "opened again on the same session")
        #expect(!steps(of: "b"), "closed, and opened on another")
        step(undo) { undo.registerUndo(withTarget: target) { _ in } }
        #expect(!steps(of: nil))
    }

    /// Compare in Video lays the laps out by the numbers they have in the video: here one less than in the Logbook.
    @Test func picturesAreComparedByTheVideosNumbers() async throws {
        let entry = try session(Self.kept())
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        let input = try #require(editor.project.dataInputs.first)
        let target = CoachingTarget()
        target.show(entry)
        let source = try #require(target.logbookSource)
        await source.load()
        try inFront(editor) {
            #expect(source.picturesCompared(lap: 3, with: .lap(2), sessionBest: 1) == nil, "no picture yet")
        }
        try await film(editor)
        // Lines of its own, over the file's: its lap 1 is the session's lap 2.
        group(editor) {
            editor.edit("Set Start/Finish") {
                $0.inputs[0].changeDataSettings {
                    $0.followsLogbookLaps = false
                    $0.lapLine = LapLineSpec(latitude: 37.5, longitude: -122)
                }
            }
        }
        try await wait("the laps are not cut at the line") {
            editor.compileReads == nil && editor.sessions[input.id]?.laps.first { $0.isComplete }?.number == 1
        }
        let camera = try #require(editor.camera(for: input.id))
        try inFront(editor) {
            try #require(source.editor === editor && source.lapInVideo(2) == 1)
            let two = try #require(source.picturesCompared(lap: 3, with: .lap(2), sessionBest: nil))
            #expect(two.lap == .init(dataInputID: input.id, videoInputID: camera, lap: 2))
            #expect(two.comparedLap == .init(dataInputID: input.id, videoInputID: camera, lap: 1))
            #expect(source.picturesCompared(lap: 3, with: .sessionBest, sessionBest: 2) == two)
            #expect(source.picturesCompared(lap: 3, with: .lap(9), sessionBest: nil) == nil, "no such lap")
            #expect(source.picturesCompared(lap: 3, with: .sessionBest, sessionBest: 3) == nil, "with itself")
            let spliced = source.picturesCompared(lap: 3, with: .fastestRolling, sessionBest: nil)
            #expect(spliced?.lap.lap == 2 && spliced?.comparedSplice == .fastestRolling)
        }
    }

    /// Show Me takes the video open on the session to the moment, by where the video has the file (#462).
    @Test func showMeMovesTheVideoOpenOnTheSession() async throws {
        let entry = try session(Self.kept())
        defer { leaveNothing(entry) }
        let editor = try await video(of: entry)
        try await film(editor)
        let input = try #require(editor.project.dataInputs.first)
        group(editor) { editor.edit("Move Data") { $0.inputs[0].sync = SyncSettings(offsetInProject: 5) } }
        let source = LogbookCoachingSource(entry: entry)
        await source.load()
        let read = try #require(source.session)
        let lap = try #require(read.laps.first { $0.number == 2 })
        let analysis = try #require(CoachingAnalysis.analyse(lap: lap, reference: .sessionBest, in: read))
        let distance = try #require(analysis.top.first).corner.lap.phaseStart
        try inFront(editor) {
            try #require(source.editor === editor)
            source.seek(to: distance, in: analysis)
            let moment = try #require(editor.project.input(input.id)).sync
                .projectTime(forInputTime: analysis.lap.time(atDistance: distance))
            #expect(moment > 30 && abs(editor.currentTime - moment) < 0.01)
        }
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
