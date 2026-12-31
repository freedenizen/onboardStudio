import ProjectModel
import SwiftUI

/// What stands above the preview, one at a time: a question that has to be answered once, else the next step. A view
/// of its own, so that a change of the Logbook draws nothing of the editor again.
struct BarAbovePreview: View {
    let editor: EditorModel

    var body: some View {
        if let question = editor.processingQuestion {
            OldVideoProcessingBar(editor: editor, question: question)
                // Another file's question is another one, and is read out as that.
                .id(question.input)
        } else if let question = editor.lineUpQuestion {
            OldVideoLineUpBar(editor: editor, question: question).id(question.input)
        } else if let (question, circuit) = editor.planQuestion {
            OldVideoPlanBar(editor: editor, question: question, circuit: circuit).id(circuit)
        } else if let question = editor.trafficQuestion {
            OldVideoTrafficBar(editor: editor, question: question).id(question.session)
        } else {
            NextStepBar(editor: editor)
        }
    }
}

/// Asked once of a video that an earlier version saved (#935), for a data file it works on otherwise than its session is
/// worked on in the Logbook: whether the video is to have the Logbook's, or the session the video's. Until it is
/// answered, and when it is closed, the video is as it was saved.
struct OldVideoProcessingBar: View {
    let editor: EditorModel
    let question: ProcessingQuestion

    private var title: String {
        ProcessingWording.questionTitle(
            editor.project.input(question.input)?.label ?? "", parts: question.inputs.count)
    }

    var body: some View {
        PromptBar(
            symbol: "questionmark.circle.fill", title: title, detail: ProcessingWording.words(question),
            identifier: "processingQuestion",
            close: .init(
                name: ProcessingWording.keep, help: ProcessingWording.keepHelp,
                identifier: "processingQuestion.keep", action: { editor.keepOwnProcessing(question) }),
            wordsWidth: 560, detailLines: 6
        ) {
            Button("Use the Logbook’s") { editor.takeLogbookProcessing(question) }
                .help(ProcessingWording.useHelp)
                .accessibilityIdentifier("processingQuestion.use")
            if question.canSave {
                Button("Save to the Session") { editor.saveProcessingToSession(question) }
                    .help(ProcessingWording.saveHelp)
                    .accessibilityIdentifier("processingQuestion.save")
            }
        }
        .onAppear { AccessibilityNotification.Announcement("\(title). \(ProcessingWording.words(question))").post() }
    }
}
