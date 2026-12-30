import Foundation
import ProjectModel

// MARK: - The question a video of an earlier version asks of a session's other logger (#936)

extension EditorModel {
    /// What is to be asked now, a file at a time: nothing before it is known which files are the Logbook's own.
    var lineUpQuestion: LineUpQuestion? {
        guard project.hasUnansweredLineUp, !mapping.sessionFiles.isEmpty else { return nil }
        return project.lineUpQuestion(
            files: mapping.sessionFiles, record: loggerRecord(of:), span: { sessions[$0]?.timeRange })
    }

    /// Use the Logbook's: one step of the video's Undo.
    func takeLogbookLineUp(_ question: LineUpQuestion) { chooseLineUp(.logbook, for: question.input) }

    /// Save to the Session: the session takes the video's line-up, as a step of the Logbook's Undo, and the video
    /// follows, as one of its own. When the Logbook could not take it the video does not follow, and is still asked.
    func saveLineUpToSession(_ question: LineUpQuestion) {
        guard let input = project.input(question.input), let lineUp = question.own,
            let entry = logbookEntry(question.session), let file = loggerRecord(of: input)
        else { return }
        guard LogbookModel.shared.takeLineUp(lineUp, of: file, on: entry) else {
            statusMessage = LoggerFollowingWording.notSaved
            return
        }
        followLineUp(
            question.inputs, lineUp,
            saying: LoggerFollowingWording.saved(question, file: input.label, session: Self.sessionTitle(entry)))
    }

    /// Closing the question keeps the video's own.
    func keepOwnLineUp(_ question: LineUpQuestion) {
        recordLineUpAnswer(question.input)
        syncFromDocument()
        statusMessage = project.input(question.input).map {
            LoggerFollowingWording.keepsOwn($0.label, parts: question.inputs.count)
        }
    }

    func followLineUp(_ ids: [InputID], _ lineUp: LoggerLineUp?, saying words: String) {
        ids.first.map(recordLineUpAnswer)
        edit(LoggerFollowingWording.undoFollow) { project in
            for id in ids { project.useLogbookLineUp(id, copy: lineUp) }
        }
        noteStep(words)
    }

    /// The project remembers that it was answered, with no step in Undo, before the step the answer makes
    /// (`recordProcessingAnswer`).
    func recordLineUpAnswer(_ id: InputID) {
        if document.record({ $0.answerLineUpQuestion(id) }) { markEdited() }
    }
}

extension LogbookModel {
    /// Has the session lined up with one of its other loggers as a video has the two; `false` when the Logbook could not
    /// take it. A step of the Logbook window's Undo, which has it too when the window is opened only later.
    func takeLineUp(_ lineUp: LoggerLineUp, of file: LogbookEntry.SourceFile, on entry: LogbookEntry) -> Bool {
        let request = LoggerByHandRequest(entry: entry, file: file)
        guard lineUpLogger(request, as: lineUp, undo: windowUndo) else { return false }
        if windowUndo == nil {
            loggers.waitingForUndo.append(
                .init(name: request.name, hash: file.contentHash, session: entry.id, now: lineUp, other: file.lineUp))
        }
        return true
    }

    /// The Logbook has a window: what a video lined up without one is in its Edit menu, each a step of its own.
    func giveLineUps(to undo: UndoManager) {
        let steps = loggers.waitingForUndo
        loggers.waitingForUndo = []
        let groupsByEvent = undo.groupsByEvent
        if undo.groupingLevel == 0 { undo.groupsByEvent = false }
        defer { undo.groupsByEvent = groupsByEvent }
        for step in steps {
            undo.beginUndoGrouping()
            register(step, undo)
            undo.endUndoGrouping()
        }
    }

    /// Takes back the line-up alone, and only while it is the one that was made: other edits of the session, and a
    /// line-up set since, may have come between.
    private func register(_ step: SessionLoggers.LineUpStep, _ undo: UndoManager) {
        undo.registerUndo(withTarget: self) { [weak undo] model in
            MainActor.assumeIsolated {
                let logbook = AppLogbook.shared
                if logbook.entry(id: step.session)?.furtherFile(contentHash: step.hash)?.lineUp == step.now {
                    _ = try? logbook.lineUpFurtherFile(contentHash: step.hash, of: step.session, as: step.other)
                    model.reload()
                }
                if let undo { model.register(step.reversed, undo) }
            }
        }
        undo.setActionName(LogbookEditName.liningUpFurtherFile(named: step.name))
    }
}

extension SessionLoggers {
    /// How a video had a session's other logger lined up, for the Logbook's Undo.
    struct LineUpStep {
        let name: String
        let hash: String
        let session: UUID
        let now: LoggerLineUp?
        let other: LoggerLineUp?

        var reversed: LineUpStep { .init(name: name, hash: hash, session: session, now: other, other: now) }
    }
}
