import AppKit
import TelemetryKit
import Testing

@testable import OnboardStudioApp
@testable import ProjectModel

// An old video's traffic marks and its session's (#937): `TrafficQuestionTests` has what is asked, these what an answer does.
extension VideoComparisonTests {
    private static let (here, there) = (TrafficSpan(start: 50, end: 55), TrafficSpan(start: 60, end: 65))

    /// A video of `entry` as one from schema 25 is, with `marks` of its own.
    private func oldVideo(of entry: LogbookEntry, marks: [TrafficSpan]) async throws -> EditorModel {
        let editor = try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
        editor.document.apply(nil, name: "Saved Before") { project in
            for index in project.inputs.indices {
                project.inputs[index].changeDataSettings { ($0.legacyOwnTraffic, $0.sessionTraffic) = (true, []) }
            }
            guard !marks.isEmpty, let id = project.dataInputs.first?.id else { return }
            project.coaching = CoachingSettings(dataInputID: id, traffic: marks)
        }
        editor.syncFromDocument()
        return editor
    }

    private func marked(_ marks: [TrafficSpan]) throws -> LogbookEntry {
        var entry = try session(nil)
        entry.coaching = marks.isEmpty ? nil : CoachingSettings(dataInputID: InputID(entry.id), traffic: marks)
        LogbookModel.shared.save(entry)
        return try #require(LogbookModel.shared.entry(id: entry.id))
    }

    /// `body` with the Logbook's window having `undo`, or no window.
    private func with(logbook undo: UndoManager?, _ body: () -> Void) {
        let before = LogbookModel.shared.windowUndo
        LogbookModel.shared.windowUndo = undo
        body()
        LogbookModel.shared.windowUndo = before
    }

    private func marks(on entry: LogbookEntry) -> [TrafficSpan]? {
        LogbookModel.shared.entry(id: entry.id)?.traffic
    }

    /// The first corner marked on the session has an open video ask, and is not in it before that is answered. Used, it
    /// is one step of the video's Undo, which gives it its own again and does not ask again.
    @Test func aCornerMarkedOnTheSessionHasTheVideoAsk() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [])
        let id = try #require(editor.project.dataInputs.first?.id)
        #expect(editor.trafficQuestion == nil && editor.ownTraffic(of: id) != nil, "nothing is marked")
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: [Self.there])
        LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: nil)
        let question = try #require(editor.trafficQuestion)
        #expect(editor.project.traffic(for: id).isEmpty && !question.canSave)

        group(editor) { editor.useSessionTraffic(question) }
        #expect(editor.project.traffic(for: id) == [Self.there] && editor.trafficQuestion == nil)
        #expect(editor.ownTraffic(of: id) == nil && editor.statusMessage == TrafficWording.usesSessions)
        #expect(editor.undoManager?.undoMenuItemTitle == "Undo Use the Session’s Marks")
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(editor.project.traffic(for: id).isEmpty && editor.ownTraffic(of: id) != nil)
        #expect(editor.trafficQuestion == nil, "Undo asks again")
    }

    /// Saved, the session has the video's marks in place of its own, and the picture is as it was. The Logbook's Undo
    /// brings its own back, in the video that follows too, and Redo the video's.
    @Test func theSessionTakesTheVideosMarks() async throws {
        let entry = try marked([Self.there])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let id = try #require(editor.project.dataInputs.first?.id)
        let question = try #require(editor.trafficQuestion)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        with(logbook: undo) { group(editor) { editor.saveTrafficToSession(question) } }
        undo.endUndoGrouping()
        #expect(marks(on: entry) == [Self.here] && editor.project.traffic(for: id) == [Self.here])
        #expect(editor.project.marksSession(of: id) == entry.id && editor.trafficQuestion == nil)
        #expect(undo.undoMenuItemTitle == "Undo Save Traffic Marks")
        undo.undo()
        #expect(marks(on: entry) == [Self.there])
        editor.logbookTrafficChanged()
        try await wait("the video does not follow") { editor.project.traffic(for: id) == [Self.there] }
        undo.redo()
        #expect(marks(on: entry) == [Self.here])
    }

    /// Without a Logbook window the step is there when it opens, and takes back nothing marked in Coaching since.
    @Test func theStepWaitsForTheLogbooksWindow() async throws {
        let entry = try marked([Self.there])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let question = try #require(editor.trafficQuestion)
        with(logbook: nil) { group(editor) { editor.saveTrafficToSession(question) } }
        let undo = UndoManager()
        undo.groupsByEvent = false
        LogbookModel.shared.giveMarks(to: undo)
        #expect(undo.undoMenuItemTitle == "Undo Save Traffic Marks" && LogbookModel.shared.marksWaitingForUndo.isEmpty)
        undo.undo()
        #expect(marks(on: entry) == [Self.there])
        undo.redo()
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: [])
        LogbookModel.shared.saveCoaching(settings, of: entry, name: "Clear Traffic Mark", undo: nil)
        undo.undo()
        #expect(marks(on: entry)?.isEmpty == true, "a mark cleared since came back")
    }

    /// Closed, the video and the session are as they were, and the answer is what the video has to save.
    @Test func leftAloneItKeepsItsOwn() async throws {
        let entry = try marked([Self.there])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let id = try #require(editor.project.dataInputs.first?.id)
        let (question, steps) = (try #require(editor.trafficQuestion), editor.document.undoSteps)
        editor.keepOwnTraffic(question)
        #expect(editor.trafficQuestion == nil && editor.ownTraffic(of: id) == question)
        #expect(editor.project.traffic(for: id) == [Self.here] && marks(on: entry) == [Self.there])
        #expect(editor.document.undoSteps == steps && editor.document.project.answeredTraffic == [entry.id])
    }

    /// A step of Coaching's Undo from before the session took the video's marks does not take those with it.
    @Test func coachingsUndoLeavesWhatAVideoSaved() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: [Self.there])
        LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: undo)
        undo.endUndoGrouping()
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let question = try #require(editor.trafficQuestion)
        with(logbook: nil) { group(editor) { editor.saveTrafficToSession(question) } }
        LogbookModel.shared.marksWaitingForUndo = []
        undo.undo()
        #expect(marks(on: entry) == [Self.here])
    }

    @Test func theBarSaysWhatEachHasAndWhatAnAnswerDoes() {
        func words(own: Int, laps: Int = 0, sessions: Int) -> String {
            func spans(_ count: Int, from start: Double) -> [TrafficSpan] {
                (0..<count).map { TrafficSpan(start: start + Double($0) * 10, end: start + Double($0) * 10 + 5) }
            }
            return TrafficWording.words(
                TrafficQuestion(
                    inputs: [], session: UUID(), own: spans(own, from: 0),
                    ownLaps: (0..<laps).map { LapMark(time: Double($0), reason: .traffic) },
                    sessions: spans(sessions, from: 500)))
        }
        let both = words(own: 2, sessions: 1)
        #expect(
            both.hasPrefix("The video has 2 corners marked as traffic or a flag. The session in the Logbook has 1 "))
        #expect(both.contains("in place of its own; other videos that follow the session leave them out too."))
        let first = words(own: 0, sessions: 1)
        #expect(first.contains("The video has no corner marked") && !first.contains("Save to the Session"))
        let alone = words(own: 1, laps: 2, sessions: 0)
        #expect(alone.contains("1 corner marked as traffic or a flag, and 2 laps left out."))
        #expect(alone.contains("has none.") && !alone.contains("Use the Session’s") && !alone.contains("in place"))
    }
}
