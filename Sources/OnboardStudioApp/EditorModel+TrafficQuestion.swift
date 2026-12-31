import AppKit
import Foundation
import ProjectModel
import TelemetryKit

// MARK: - Whose traffic marks an old video has (#937)

extension EditorModel {
    /// What is to be asked now, a session at a time.
    var trafficQuestion: TrafficQuestion? { project.trafficQuestion(entry: logbookEntry) }

    /// The marks of a data file and of its session, while the file has the video's own.
    func ownTraffic(of id: InputID) -> TrafficQuestion? { project.ownTraffic(of: id, entry: logbookEntry) }

    /// The file a question is about, by its name, in a video with others.
    func trafficFile(_ question: TrafficQuestion) -> String? {
        let hasOthers = project.dataInputs.contains { !question.inputs.contains($0.id) }
        return hasOthers ? question.inputs.first.flatMap { project.input($0)?.label } : nil
    }

    /// Use the Session's: one step of the video's Undo.
    func useSessionTraffic(_ question: TrafficQuestion) {
        recordTrafficAnswer(question)
        edit(TrafficWording.undoFollow) { $0.useSessionTraffic(question, marks: question.sessions, took: false) }
        noteStep(TrafficWording.usesSessions)
    }

    /// Save to the Session. Laps left out in the video need the session's file as the Logbook reads it; without it
    /// nothing is saved, and the video is still asked. Returns whether it was saved.
    func saveTrafficToSession(_ question: TrafficQuestion) async -> Bool {
        guard let entry = logbookEntry(question.session) else { return false }
        var session: TelemetrySession?
        if !question.ownLaps.isEmpty {
            session = await LogbookModel.shared.session(for: entry)
            if let why = LapsUnavailable(logbookEntry(question.session) ?? entry, readAs: session) {
                statusMessage = TrafficWording.lapsNotSaved(why)
                return false
            }
        }
        // Reading the file may have taken long enough for another mark, or another answer.
        guard question.inputs.first.flatMap(ownTraffic(of:)) == question else {
            statusMessage = TrafficWording.changedMeanwhile
            return false
        }
        return saveTraffic(question, lapsIn: session)
    }

    /// The session takes what was marked in the video, as a step of the Logbook's Undo, and the video follows, as one of
    /// its own. When the Logbook could not take it the video does not follow, and is still asked.
    func saveTraffic(_ question: TrafficQuestion, lapsIn session: TelemetrySession?) -> Bool {
        guard let settings = project.coaching, let entry = logbookEntry(question.session) else { return false }
        let lapsAreIts = project.input(settings.dataInputID)?.dataSettings?.followsLogbookLaps == true
        guard
            let kept = LogbookModel.shared.takeMarks(of: settings, lapsAreIts: lapsAreIts, in: session, on: entry)
        else {
            statusMessage = TrafficWording.notSaved
            return false
        }
        recordTrafficAnswer(question)
        edit(TrafficWording.undoSaveInVideo) { $0.useSessionTraffic(question, marks: kept.traffic, took: true) }
        noteStep(TrafficWording.saved(question, session: Self.sessionTitle(entry)))
        return true
    }

    /// Closing the question leaves the video with its own.
    func keepOwnTraffic(_ question: TrafficQuestion) {
        recordTrafficAnswer(question)
        syncFromDocument()
        statusMessage = TrafficWording.keepsOwn
    }

    /// The project remembers that it was answered, with no step in Undo, before the step the answer makes.
    private func recordTrafficAnswer(_ question: TrafficQuestion) {
        if document.record({ $0.answerTrafficQuestion(question.session) }) { markEdited() }
    }
}

extension LogbookModel {
    /// Marks made in a video that its session took, as a step of the Logbook's Undo. It takes back these alone, as every
    /// edit there does (#1076): marks and other choices made in Coaching since stay (#1081).
    final class MarksStep {
        /// What choosing it writes: the save taken back, or made again.
        fileprivate(set) var next: LogbookChange
        fileprivate weak var undo: UndoManager?

        fileprivate init(takingBack change: LogbookChange) { next = change.reversed }
    }

    /// Has the session take what was marked in a video of it, and returns the session as it is then; `nil` when the
    /// Logbook could not. A step of the Logbook window's Undo, which has it too when the window is opened only later.
    func takeMarks(
        of video: CoachingSettings, lapsAreIts: Bool, in session: TelemetrySession?, on given: LogbookEntry
    ) -> LogbookEntry? {
        let logbook = AppLogbook.shared
        guard let before = logbook.entry(id: given.id) else { return nil }
        var entry = before
        entry.takeMarks(of: video, lapsAreIts: lapsAreIts, in: session)
        guard entry != before else { return entry }
        do { try logbook.save(entry) } catch { return nil }
        reload()
        let step = MarksStep(takingBack: LogbookChange(of: before, to: logbook.entry(id: entry.id) ?? entry))
        if let windowUndo { register(step, windowUndo) } else { marksWaitingForUndo.append(step) }
        return entry
    }

    /// The Logbook has a window: what videos saved to their sessions without one is in its Edit menu, each a step of
    /// its own.
    func giveMarks(to undo: UndoManager) {
        let steps = marksWaitingForUndo
        marksWaitingForUndo = []
        let groupsByEvent = undo.groupsByEvent
        if undo.groupingLevel == 0 { undo.groupsByEvent = false }
        defer { undo.groupsByEvent = groupsByEvent }
        for step in steps {
            undo.beginUndoGrouping()
            register(step, undo)
            undo.endUndoGrouping()
        }
    }

    private func register(_ step: MarksStep, _ undo: UndoManager) {
        step.undo = undo
        if !marksSteps.contains(where: { $0 === step }) { marksSteps.append(step) }
        undo.registerUndo(withTarget: step) { [weak self, weak undo] step in
            MainActor.assumeIsolated {
                guard let self else { return }
                let made = try? AppLogbook.shared.apply(step.next)
                self.reload()
                step.next = (made ?? step.next).reversed
                if let undo { self.register(step, undo) }
            }
        }
        undo.setActionName(TrafficWording.undoSave)
    }

    /// A session was written outside the window's Undo, as Coaching does. Where that took away the last of what a step
    /// saved, the step goes, so that Edit ▸ Undo does not name one that does nothing (#1081). One with nothing to do
    /// already stays: an edit above it in the menu, taken back, gives it that again.
    func dropMarksSteps(overtakenBy written: LogbookEntry, on before: LogbookEntry) {
        func isOvertaken(_ step: MarksStep) -> Bool { step.next.alters(before) && !step.next.alters(written) }
        marksWaitingForUndo.removeAll(where: isOvertaken)
        for step in marksSteps where isOvertaken(step) {
            step.undo?.removeAllActions(withTarget: step)
            marksSteps.removeAll { $0 === step }
            // Nobody is told of steps dropped, and Edit ▸ Undo may have been named for them.
            UndoMenuState.shared.scheduleRefresh()
        }
    }
}
