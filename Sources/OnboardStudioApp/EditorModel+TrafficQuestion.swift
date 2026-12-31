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

    /// Use the Session's: one step of the video's Undo.
    func useSessionTraffic(_ question: TrafficQuestion) {
        followTraffic(question, marks: question.sessions, took: false, saying: TrafficWording.usesSessions)
    }

    /// Save to the Session: the session takes what was marked in the video, as a step of the Logbook's Undo, and the
    /// video follows, as one of its own; its picture is as it was. When the Logbook could not take it the video does not
    /// follow, and is still asked.
    func saveTrafficToSession(_ question: TrafficQuestion) {
        guard let settings = project.coaching, let entry = logbookEntry(question.session) else { return }
        let lapsAreIts = project.input(settings.dataInputID)?.dataSettings?.followsLogbookLaps == true
        guard let kept = LogbookModel.shared.takeMarks(of: settings, lapsAreIts: lapsAreIts, on: entry) else {
            statusMessage = TrafficWording.notSaved
            return
        }
        followTraffic(
            question, marks: kept.traffic, took: true,
            saying: TrafficWording.saved(session: Self.sessionTitle(entry)))
    }

    /// Closing the question leaves the video with its own.
    func keepOwnTraffic(_ question: TrafficQuestion) {
        recordTrafficAnswer(question)
        syncFromDocument()
        statusMessage = TrafficWording.keepsOwn
    }

    private func followTraffic(_ question: TrafficQuestion, marks: [TrafficSpan], took: Bool, saying words: String) {
        recordTrafficAnswer(question)
        edit(TrafficWording.undoFollow) { $0.useSessionTraffic(question, marks: marks, took: took) }
        noteStep(words)
    }

    /// The project remembers that it was answered, with no step in Undo, before the step the answer makes.
    private func recordTrafficAnswer(_ question: TrafficQuestion) {
        if document.record({ $0.answerTrafficQuestion(question.session) }) { markEdited() }
    }
}

extension LogbookModel {
    /// Marks made in a video that its session took, for the Logbook's Undo.
    struct MarksStep {
        let session: UUID
        /// The laps it had, which the choices go by.
        let laps: LogbookEntry.LapsRead
        let now: LogbookEntry.Marks
        let other: LogbookEntry.Marks

        var reversed: MarksStep { .init(session: session, laps: laps, now: other, other: now) }
    }

    /// Has the session take what was marked in a video of it, and returns the session as it is then; `nil` when the
    /// Logbook could not. A step of the Logbook window's Undo, which has it too when the window is opened only later.
    func takeMarks(of video: CoachingSettings, lapsAreIts: Bool, on given: LogbookEntry) -> LogbookEntry? {
        let logbook = AppLogbook.shared
        guard var entry = logbook.entry(id: given.id) else { return nil }
        let before = entry.marks
        entry.takeMarks(of: video, lapsAreIts: lapsAreIts)
        guard entry.marks != before else { return entry }
        do { try logbook.save(entry) } catch { return nil }
        reload()
        let step = MarksStep(session: entry.id, laps: .init(entry), now: entry.marks, other: before)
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

    /// Takes back these marks alone, and only while they are the ones that were made: others, and other choices, may
    /// have been made in Coaching since. None once the session's laps have been timed again, as Coaching's own Undo.
    private func register(_ step: MarksStep, _ undo: UndoManager) {
        undo.registerUndo(withTarget: self) { [weak undo] model in
            MainActor.assumeIsolated {
                let logbook = AppLogbook.shared
                if var entry = logbook.entry(id: step.session), entry.isTimed(as: step.laps),
                    entry.putBack(step.other, after: step.now)
                {
                    try? logbook.save(entry)
                    model.reload()
                }
                if let undo { model.register(step.reversed, undo) }
            }
        }
        undo.setActionName(TrafficWording.undoSave)
    }
}

enum TrafficWording {
    static let undoFollow = "Use the Session’s Marks"
    static let undoSave = "Save Traffic Marks"

    static let title = "This video’s traffic marks are not its session’s"

    /// What each has marked, and what each answer does.
    static func words(_ question: TrafficQuestion) -> String {
        var words = ["\(here(question)) \(there(question))"]
        if !question.sessions.isEmpty {
            words.append("Use the Session’s, and the video leaves those out and follows what is marked in Coaching.")
        }
        if question.canSave {
            words.append(
                "Save to the Session, and the session has the video’s"
                    + (question.sessions.isEmpty || question.own.isEmpty ? "" : " in place of its own")
                    + "; other videos that follow the session leave them out too.")
        }
        words.append("Close this to keep the video as it is.")
        return words.joined(separator: " ")
    }

    private static func here(_ question: TrafficQuestion) -> String {
        let laps = question.ownLaps.count
        let left = question.canSave && laps > 0 ? ", and \(laps == 1 ? "a lap" : "\(laps) laps") left out" : ""
        return "The video has \(corners(question.own.count))\(left)."
    }

    private static func there(_ question: TrafficQuestion) -> String {
        "The session in the Logbook has \(question.sessions.isEmpty ? "none" : corners(question.sessions.count))."
    }

    private static func corners(_ count: Int) -> String {
        switch count {
        case 0: "no corner marked as traffic or a flag"
        case 1: "1 corner marked as traffic or a flag"
        default: "\(count) corners marked as traffic or a flag"
        }
    }

    /// Beside the comparison in the video.
    static func inVideo(_ question: TrafficQuestion) -> String {
        "This video has traffic marks of its own: \(corners(question.own.count)). What is marked in Coaching does not "
            + "change it."
    }

    /// Beside the mark in Coaching.
    static let inCoaching = "The open video has traffic marks of its own. What is marked here does not change it."

    static func saved(session: String) -> String {
        "Saved the traffic marks to \(session). The video follows what is marked there."
    }
    static let usesSessions =
        "The video leaves out the corners marked on its session, and follows what is marked there."
    static let keepsOwn = "The video keeps its own traffic marks, and you are not asked again."
    static let notSaved = "The session could not be saved. The video keeps its own traffic marks."

    static let useHelp = "Leave out the corners marked on the session, now and as they are marked in Coaching"
    static let saveHelp = "Give the session what is marked in this video, and have the video follow the session"
    static let keep = "Keep This Video’s Marks"
    static let keepHelp = "Leave the video and the session as they are, and do not ask again"
}
