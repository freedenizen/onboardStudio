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

    /// `body` as one step of the Logbook window's Undo.
    private func inLogbook(_ undo: UndoManager, _ body: () -> Void) {
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        with(logbook: undo, body)
        undo.endUndoGrouping()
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
        inLogbook(undo) { group(editor) { #expect(editor.saveTraffic(question, lapsIn: nil)) } }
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

    /// The video's Undo of that is the video's alone: it has its own marks again, and the session keeps what it took.
    @Test func theVideosUndoLeavesTheSessionWhatItTook() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let id = try #require(editor.project.dataInputs.first?.id)
        let question = try #require(editor.trafficQuestion)
        inLogbook(UndoManager()) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
        #expect(editor.undoManager?.undoMenuItemTitle == "Undo Save Traffic Marks to the Session")
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(marks(on: entry) == [Self.here] && editor.project.traffic(for: id) == [Self.here])
        #expect(editor.project.marksSession(of: id) == nil && editor.ownTraffic(of: id)?.own == [Self.here])
        #expect(editor.trafficQuestion == nil)
    }

    /// A lap left out in the video is left out on the session as in its own table (#554): the best lap, the optimal and
    /// the rolling one are read without it. The Logbook's Undo gives those back.
    @Test func aLapLeftOutTakesTheSessionsFiguresWithIt() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let best = try #require(entry.bestLapNumber)
        let session = try #require(await LogbookModel.shared.session(for: entry))
        let lap = try #require(session.laps.first { $0.number == best })
        let editor = try await oldVideo(of: entry, marks: [])
        editor.document.apply(nil, name: "Leave a Lap Out") { project in
            guard let id = project.dataInputs.first?.id else { return }
            project.coaching = CoachingSettings(dataInputID: id, lapMarks: [LapMark(lap: lap, reason: .traffic)])
        }
        editor.syncFromDocument()
        let question = try #require(editor.trafficQuestion)
        #expect(!question.differs && question.ownLaps.count == 1)

        let undo = UndoManager()
        inLogbook(undo) { group(editor) { #expect(editor.saveTraffic(question, lapsIn: session)) } }
        let saved = try #require(LogbookModel.shared.entry(id: entry.id))
        var asInItsTable = entry
        asInItsTable.markLap(best, as: .traffic, in: session)
        #expect(saved.laps.first { $0.number == best }?.notCounted == .traffic && saved.bestLapNumber != best)
        #expect(saved.laps == asInItsTable.laps && saved.bestLap == asInItsTable.bestLap)
        #expect(saved.optimalLap == asInItsTable.optimalLap && saved.corners == asInItsTable.corners)
        #expect(saved.fastestRollingLap == asInItsTable.fastestRollingLap)
        undo.undo()
        let back = try #require(LogbookModel.shared.entry(id: entry.id))
        #expect(back.laps == entry.laps && back.bestLapNumber == best && back.bestLap == entry.bestLap)
        #expect(back.optimalLap == entry.optimalLap && back.corners == entry.corners && back.lapMarks.isEmpty)
        undo.redo()
        #expect(LogbookModel.shared.entry(id: entry.id)?.bestLapNumber == saved.bestLapNumber)
    }

    /// Without the session's file the laps cannot be left out there: nothing is saved, it says why, and still asks.
    @Test func withoutTheFileNothingIsSaved() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        editor.document.apply(nil, name: "Leave a Lap Out") {
            $0.coaching?.lapMarks = [LapMark(time: 1, reason: .traffic)]
        }
        editor.syncFromDocument()
        let question = try #require(editor.trafficQuestion)
        try FileManager.default.removeItem(at: directory.appending(path: "laps.csv"))
        LogbookModel.shared.sessions[entry.id] = nil
        #expect(await editor.saveTrafficToSession(question) == false)
        #expect(marks(on: entry)?.isEmpty == true && editor.trafficQuestion == question)
        #expect(editor.statusMessage == TrafficWording.lapsNotSaved(.fileNotRead))
    }

    /// A session taken out of the Logbook under the question: not saved, said so, and nothing is noted as answered.
    @Test func aSessionThatCannotTakeThemLeavesTheVideo() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let (question, steps) = (try #require(editor.trafficQuestion), editor.document.undoSteps)
        try AppLogbook.shared.remove(id: entry.id)
        #expect(!editor.saveTraffic(question, lapsIn: nil))
        #expect(editor.statusMessage == TrafficWording.notSaved && editor.document.undoSteps == steps)
        #expect(editor.document.project.answeredTraffic.isEmpty)
    }

    private func coach(_ entry: LogbookEntry, marking marks: [TrafficSpan]) {
        let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: marks)
        LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: nil)
    }

    /// Another corner marked in Coaching since stays, and what the video saved is taken off, or put on, beside it (#1081).
    @Test func aCornerMarkedSinceStaysWhenTheSaveIsTakenBack() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let question = try #require(editor.trafficQuestion)
        let undo = UndoManager()
        inLogbook(undo) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
        coach(entry, marking: [Self.here, Self.there])
        #expect(undo.undoMenuItemTitle == "Undo Save Traffic Marks")
        undo.undo()
        #expect(marks(on: entry) == [Self.there])
        undo.redo()
        #expect(marks(on: entry).map(Set.init) == [Self.here, Self.there])
        undo.undo()
        #expect(marks(on: entry) == [Self.there])
    }

    /// The step stays whatever is done in Coaching (#1081). With what it saved cleared there it does nothing, and its Redo
    /// marks nothing again; with it put back there it takes it off.
    @Test(arguments: [false, true]) func aSaveClearedInCoachingIsLeftCleared(isPutBack: Bool) async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let question = try #require(editor.trafficQuestion)
        let (undo, coaching) = (UndoManager(), UndoManager())
        (undo.groupsByEvent, coaching.groupsByEvent) = (false, false)
        inLogbook(undo) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
        clearMarks(on: entry, coaching)
        #expect(marks(on: entry)?.isEmpty == true && undo.undoMenuItemTitle == "Undo Save Traffic Marks")
        if !isPutBack {
            undo.undo()
            #expect((marks(on: entry) ?? []).isEmpty && undo.redoMenuItemTitle == "Redo Save Traffic Marks")
            undo.redo()
            #expect((marks(on: entry) ?? []).isEmpty && undo.undoMenuItemTitle == "Undo Save Traffic Marks")
        }
        coaching.undo()
        #expect(marks(on: entry) == [Self.here])
        undo.undo()
        #expect((marks(on: entry) ?? []).isEmpty && !undo.canUndo)
        undo.redo()
        #expect(marks(on: entry) == [Self.here])
    }

    /// What the save made is taken back, made again and taken back, with a corner marked over part of it in between.
    /// The session's own mark is back around that corner each time.
    @Test func aSavedMarkCutIntoSinceIsTakenBackAndMadeAgain() async throws {
        let (own, saved) = (TrafficSpan(start: 20, end: 40), TrafficSpan(start: 10, end: 50))
        let entry = try marked([own])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [saved])
        let question = try #require(editor.trafficQuestion)
        let undo = UndoManager()
        inLogbook(undo) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
        coach(entry, marking: [saved].marking(35, 60, as: .flag))
        func ends() -> [[Double]]? { marks(on: entry)?.map { [$0.start, $0.end] } }
        #expect(ends() == [[10, 35], [35, 60]])
        for _ in 0..<2 {
            undo.undo()
            #expect(ends() == [[20, 35], [35, 60]] && marks(on: entry)?.first?.id == own.id)
            undo.redo()
            #expect(ends() == [[10, 35], [35, 60]] && marks(on: entry)?.first?.id == saved.id)
        }
    }

    /// A lap the video left out and Coaching counts again stays counted (#1081), and with the lap left out again there it
    /// is the step's to take back.
    @Test func aLapCountedAgainInCoachingStaysCounted() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let best = try #require(entry.bestLapNumber)
        let session = try #require(await LogbookModel.shared.session(for: entry))
        let editor = try await oldVideo(of: entry, marks: [])
        editor.document.apply(nil, name: "Leave a Lap Out") { project in
            guard let id = project.dataInputs.first?.id, let lap = session.laps.first(where: { $0.number == best })
            else { return }
            project.coaching = CoachingSettings(dataInputID: id, lapMarks: [LapMark(lap: lap, reason: .traffic)])
        }
        editor.syncFromDocument()
        let question = try #require(editor.trafficQuestion)
        let (undo, coaching) = (UndoManager(), UndoManager())
        inLogbook(undo) { group(editor) { _ = editor.saveTraffic(question, lapsIn: session) } }
        #expect(LogbookModel.shared.entry(id: entry.id)?.lapMarks.count == 1)
        #expect(await LogbookModel.shared.markLap(best, of: entry.id, as: nil, undo: coaching) == nil)
        for step in [undo.undo, undo.redo] {
            step()
            let now = try #require(LogbookModel.shared.entry(id: entry.id))
            #expect(now.lapMarks.isEmpty && now.laps == entry.laps && now.bestLapNumber == best)
        }

        coaching.undo()
        #expect(LogbookModel.shared.entry(id: entry.id)?.lapMarks.count == 1)
        undo.undo()
        let back = try #require(LogbookModel.shared.entry(id: entry.id))
        #expect(back.lapMarks.isEmpty && back.laps == entry.laps && back.bestLapNumber == best)
        undo.redo()
        #expect(LogbookModel.shared.entry(id: entry.id)?.lapMarks.count == 1)
    }

    private func grouped(_ undo: UndoManager, _ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    private func clearMarks(on entry: LogbookEntry, _ coaching: UndoManager) {
        let none = CoachingSettings(dataInputID: InputID(entry.id))
        grouped(coaching) {
            LogbookModel.shared.saveCoaching(none, of: entry, name: "Clear Traffic Mark", undo: coaching)
        }
    }

    /// Two videos' marks, the second in place of the first: with the second taken back, so can the first be.
    @Test func aSaveUnderAnotherIsKept() async throws {
        let entry = try marked([])
        defer { leaveNothing(entry) }
        let undo = UndoManager()
        for span in [Self.here, Self.there] {
            let editor = try await oldVideo(of: entry, marks: [span])
            let question = try #require(editor.trafficQuestion)
            inLogbook(undo) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
        }
        #expect(marks(on: entry) == [Self.there])
        let since = TrafficSpan(start: 70, end: 75)
        coach(entry, marking: [Self.there, since])
        undo.undo()
        #expect(marks(on: entry) == [Self.here, since])
        undo.undo()
        #expect(marks(on: entry) == [since])
    }

    /// Without a Logbook window the step is there when it opens, and puts back nothing cleared in Coaching since.
    @Test func theStepWaitsForTheLogbooksWindow() async throws {
        let entry = try marked([Self.there])
        defer { leaveNothing(entry) }
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let question = try #require(editor.trafficQuestion)
        with(logbook: nil) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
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
        #expect(marks(on: entry) == [Self.there], "the session's own, and not the one cleared since")
    }

    /// Two data files of two sessions: each is asked about on its own, by its name, and an answer is of that one alone.
    @Test func ofTwoFilesTheOneAskedAboutIsNamed() async throws {
        let entry = try marked([Self.there])
        let editor = try await oldVideo(of: entry, marks: [])
        var other = try session(nil)
        defer { leaveNothing(entry, other) }
        other.coaching = CoachingSettings(dataInputID: InputID(other.id), traffic: [Self.there])
        LogbookModel.shared.save(other)
        let first = try #require(editor.project.dataInputs.first)
        var second = first
        (second.id, second.label) = (InputID(), "other.csv")
        second.changeDataSettings { $0.logbookEntryID = other.id }
        editor.document.apply(nil, name: "Add") { [second] project in
            project.inputs.append(second)
            project.coaching = CoachingSettings(dataInputID: second.id, traffic: [Self.here])
        }
        editor.syncFromDocument()
        let question = try #require(editor.trafficQuestion)
        #expect(question.inputs == [first.id] && question.own.isEmpty && !question.canSave)
        let words = TrafficWording.words(question, file: editor.trafficFile(question))
        #expect(words.hasPrefix("The video has no corner marked as traffic or a flag in “\(first.label)”."))
        group(editor) { editor.useSessionTraffic(question) }
        #expect(editor.project.traffic(for: first.id) == [Self.there])
        #expect(editor.project.traffic(for: second.id) == [Self.here], "the other file's marks")
        #expect(editor.trafficQuestion?.inputs == [second.id] && editor.trafficQuestion?.own == [Self.here])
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

    /// What Coaching's Undo held of the session goes when it is changed from elsewhere, so that Edit ▸ Undo names no step
    /// that does nothing; the steps of another session, and other edits, stay.
    @Test func coachingsUndoDropsWhatAVideoOvertook() async throws {
        let (entry, other) = (try marked([]), try marked([]))
        defer { leaveNothing(entry, other) }
        let undo = UndoManager()
        undo.groupsByEvent = false
        func mark(_ entry: LogbookEntry, _ marks: [TrafficSpan]) {
            undo.beginUndoGrouping()
            let settings = CoachingSettings(dataInputID: InputID(entry.id), traffic: marks)
            LogbookModel.shared.saveCoaching(settings, of: entry, name: "Mark Traffic", undo: undo)
            undo.endUndoGrouping()
        }
        mark(entry, [Self.there])
        mark(entry, [Self.there, TrafficSpan(start: 70, end: 75)])
        undo.undo()
        #expect(marks(on: entry) == [Self.there] && undo.canUndo && undo.canRedo, "its own steps drop nothing")
        let editor = try await oldVideo(of: entry, marks: [Self.here])
        let question = try #require(editor.trafficQuestion)
        with(logbook: nil) { group(editor) { _ = editor.saveTraffic(question, lapsIn: nil) } }
        LogbookModel.shared.marksWaitingForUndo = []
        #expect(!undo.canUndo && !undo.canRedo && marks(on: entry) == [Self.here])

        // Compared with a lap of the other session, whose laps are then timed again: it is compared with the best.
        mark(other, [Self.there])
        undo.beginUndoGrouping()
        let settings = CoachingSettings(
            dataInputID: InputID(entry.id), reference: .logbook(entryID: other.id, lap: 2), traffic: [Self.here])
        LogbookModel.shared.saveCoaching(settings, of: entry, name: "Change Coaching Reference", undo: undo)
        undo.endUndoGrouping()
        #expect(undo.undoMenuItemTitle == "Undo Change Coaching Reference")
        #expect(try AppLogbook.shared.forgetLaps(ofSession: other.id).map(\.id) == [entry.id])
        LogbookModel.shared.reload()
        #expect(undo.undoMenuItemTitle == "Undo Mark Traffic", "a step of the other session")
        undo.undo()
        #expect(marks(on: other)?.isEmpty == true && !undo.canUndo)
    }

    @Test func theBarSaysWhatEachHasAndWhatAnAnswerDoes() {
        func asked(own: Int, laps: Int = 0, sessions: Int, parts: Int = 1) -> TrafficQuestion {
            func spans(_ count: Int, from start: Double) -> [TrafficSpan] {
                (0..<count).map { TrafficSpan(start: start + Double($0) * 10, end: start + Double($0) * 10 + 5) }
            }
            return TrafficQuestion(
                inputs: (0..<parts).map { _ in InputID() }, session: UUID(), own: spans(own, from: 0),
                ownLaps: (0..<laps).map { LapMark(time: Double($0), reason: .traffic) },
                sessions: spans(sessions, from: 500))
        }
        func words(_ question: TrafficQuestion, file: String? = nil) -> String {
            TrafficWording.words(question, file: file)
        }
        let both = words(asked(own: 2, sessions: 1))
        #expect(
            both.hasPrefix("The video has 2 corners marked as traffic or a flag. The session in the Logbook has 1."))
        #expect(
            both.contains("in place of its own.") && both.contains("this one too") && both.contains("Logbook’s Undo"))
        #expect(!both.contains("split") && words(asked(own: 1, sessions: 0, parts: 2)).contains("each part of a split"))
        let first = asked(own: 0, sessions: 1)
        #expect(
            words(first, file: "a.csv").hasPrefix("The video has no corner marked as traffic or a flag in “a.csv”."))
        #expect(!words(first).contains("Save to the Session"))
        let alone = words(asked(own: 1, laps: 2, sessions: 0))
        #expect(alone.contains("1 corner marked as traffic or a flag, and 2 laps left out."))
        #expect(alone.contains("has none.") && !alone.contains("Use the Session’s") && !alone.contains("in place"))
    }

    /// Laps alone are no difference in the marks, and no video draws by them.
    @Test func lapsAloneAreAskedAboutAsLaps() {
        let laps = TrafficQuestion(
            inputs: [InputID()], session: UUID(), own: [], ownLaps: [LapMark(time: 1, reason: .flag)], sessions: [])
        #expect(TrafficWording.title(laps) == "Laps left out in this video count in its session")
        let words = TrafficWording.words(laps, file: nil)
        #expect(
            words.hasPrefix("The video has 1 lap left out. Save to the Session, and the session leaves it out as well"))
        #expect(!words.contains("corner") && !words.contains("Use the Session’s") && !words.contains("Every video"))
        #expect(TrafficWording.inVideo(laps).hasSuffix("and has none of its own."))
    }
}
