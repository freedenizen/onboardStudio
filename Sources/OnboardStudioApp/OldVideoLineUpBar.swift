import ProjectModel
import SwiftUI

/// Asked once of a video that an earlier version saved (#936), for the file of a session's other logger that does not lie
/// beside the first as the session has the two lined up in the Logbook: whether the video is to have the Logbook's
/// line-up, or the session the video's. Until it is answered, and when it is closed, the video is as it was saved.
struct OldVideoLineUpBar: View {
    let editor: EditorModel
    let question: LineUpQuestion

    private var title: String {
        LoggerFollowingWording.questionTitle(question, file: editor.project.input(question.input)?.label ?? "")
    }

    private var words: String {
        LoggerFollowingWording.words(question, first: editor.project.input(question.first)?.label ?? "")
    }

    var body: some View {
        PromptBar(
            symbol: "questionmark.circle.fill", title: title, detail: words, identifier: "lineUpQuestion",
            close: .init(
                name: LoggerFollowingWording.keep, help: LoggerFollowingWording.keepHelp,
                identifier: "lineUpQuestion.keep", action: { editor.keepOwnLineUp(question) }),
            wordsWidth: 560, detailLines: 6
        ) {
            if question.logbooks != nil {
                Button("Use the Logbook’s") { editor.takeLogbookLineUp(question) }
                    .help(LoggerFollowingWording.useHelp)
                    .accessibilityIdentifier("lineUpQuestion.use")
            }
            if question.own != nil {
                Button("Save to the Session") { editor.saveLineUpToSession(question) }
                    .help(LoggerFollowingWording.saveHelp)
                    .accessibilityIdentifier("lineUpQuestion.save")
            }
        }
        .onAppear { AccessibilityNotification.Announcement("\(title). \(words)").post() }
    }
}
