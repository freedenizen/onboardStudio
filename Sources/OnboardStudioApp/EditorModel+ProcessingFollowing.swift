import Foundation
import ProjectModel

// MARK: - Following how a session's data is worked on (#935)

extension EditorModel {
    /// How the data of a session is worked on in the Logbook; `nil` while the cars cannot be read.
    func processingInForce(for entry: LogbookEntry) -> DataProcessing? {
        LogbookGlance.shared.mappings?.processing(for: entry)
    }

    /// The same for a data file that follows its session; `nil` for one that does not, or whose session is not here.
    func processingInForce(for input: Input) -> DataProcessing? {
        guard let settings = input.dataSettings, settings.takesLogbookProcessing else { return nil }
        return settings.settingsSessionID.flatMap(logbookEntry).flatMap(processingInForce(for:))
    }

    /// Whose settings a data file has, for its inspector.
    func processingSource(_ settings: DataInputSettings) -> ProcessingSource {
        ProcessingSource(settings, isInLogbook: settings.settingsSessionID.flatMap(logbookEntry) != nil)
    }

    /// What the inspector's pop-up offers of a data file; empty for one that has no session to follow.
    func processingChoices(of input: Input) -> [ProcessingSource] {
        guard let settings = input.dataSettings else { return [] }
        return processingSource(settings).choices(canFollow: mapping.sessionFiles[input.id] != nil)
    }

    /// Has a data file worked on as its session is in the Logbook, or as this video says: one step of Undo.
    func chooseProcessing(_ source: ProcessingSource, for id: InputID) {
        guard let input = project.input(id), let settings = input.dataSettings, processingSource(settings) != source
        else { return }
        switch source {
        case .logbook:
            guard let entry = settings.settingsSessionID.flatMap(logbookEntry), let now = processingInForce(for: entry)
            else {
                statusMessage = ProcessingWording.unreadable
                return
            }
            // The other halves of a file nobody has answered for follow with it: this is the answer.
            let ids = project.unansweredParts(with: id)
            followProcessing(
                ids.isEmpty ? [id] : ids, now,
                saying: ProcessingWording.follows(
                    input.label, session: Self.sessionTitle(entry), before: settings, parts: max(ids.count, 1)))
        case .own:
            edit("Use This Video’s Own Processing") { $0.useOwnProcessing(id) }
            statusMessage = ProcessingWording.isOwn(input.label, settings)
        case .kept: return
        }
    }
}

// MARK: - The question a video of an earlier version asks

extension EditorModel {
    /// What is to be asked now, a file at a time: nothing while the Logbook's cars cannot be read, or before it is
    /// known which files are its sessions' own.
    var processingQuestion: ProcessingQuestion? {
        guard project.hasUnansweredProcessing, !mapping.sessionFiles.isEmpty,
            let mappings = LogbookGlance.shared.mappings
        else { return nil }
        return project.processingQuestion(files: mapping.sessionFiles, in: mappings, entry: logbookEntry)
    }

    /// Use the Logbook's: one step of the video's Undo.
    func takeLogbookProcessing(_ question: ProcessingQuestion) { chooseProcessing(.logbook, for: question.input) }

    /// Save to the Session: the session takes the video's settings, as a step of the mappings' Undo, and the video
    /// follows, as one of its own. When the Logbook could not take them the video does not follow, and is still asked:
    /// it would be read another way.
    func saveProcessingToSession(_ question: ProcessingQuestion) {
        guard let input = project.input(question.input), let settings = input.dataSettings,
            let entry = logbookEntry(question.session)
        else { return }
        let edit = LogbookMappingEdit(saving: settings, to: entry)
        LogbookModel.shared.changeMappings([edit])
        guard let taken = logbookEntry(question.session),
            let now = LogbookGlance.shared.mappings?.processing(for: taken, ifItTook: edit)
        else {
            statusMessage = ProcessingWording.notSaved
            return
        }
        followProcessing(
            question.inputs, now,
            saying: ProcessingWording.saved(question, file: input.label, session: Self.sessionTitle(taken)))
    }

    /// Closing the question keeps the video's own.
    func keepOwnProcessing(_ question: ProcessingQuestion) {
        recordProcessingAnswer(question.input)
        syncFromDocument()
        statusMessage = project.input(question.input).map {
            ProcessingWording.keepsOwn($0.label, parts: question.inputs.count)
        }
    }

    /// Changes what a data file has of its own, as one step of Undo. It is the driver's from then on, so it is not asked
    /// about.
    func changeOwnProcessing(_ id: InputID, name: String, _ change: (inout DataInputSettings) -> Void) {
        var after = project
        after.changeOwnProcessing(id, change)
        guard after != project else { return }
        recordProcessingAnswer(id)
        edit(name) { $0.changeOwnProcessing(id, change) }
    }

    private func followProcessing(_ ids: [InputID], _ now: DataProcessing, saying words: String) {
        ids.first.map(recordProcessingAnswer)
        edit("Use the Logbook’s Processing") { project in
            for id in ids { project.useLogbookProcessing(id, copy: now) }
        }
        noteStep(words)
    }

    /// The project remembers that it was answered, with no step in Undo, before the step the answer makes: Undo of
    /// that leaves the document edited, so what is remembered is saved though nothing else is. The window's copy of the
    /// project is not told here.
    private func recordProcessingAnswer(_ id: InputID) {
        if document.record({ $0.answerProcessingQuestion(id) }) { markEdited() }
    }
}
