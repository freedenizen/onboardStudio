import ProjectModel
import SwiftUI

/// Asked once of a video that an earlier version saved (#937), which has a plan for next time that its circuit has not:
/// whether the circuit is to have it. The plan is no part of the picture, and the video is as it was saved either way.
struct OldVideoPlanBar: View {
    let editor: EditorModel
    let question: PlanQuestion
    let circuit: String

    private var title: String { PlanWording.questionTitle(circuit: circuit) }
    private var words: String { PlanWording.words(question) }

    var body: some View {
        PromptBar(
            symbol: "questionmark.circle.fill", title: title, detail: words, identifier: "planQuestion",
            close: .init(
                name: PlanWording.leave, help: PlanWording.leaveHelp, identifier: "planQuestion.leave",
                action: { editor.leavePlanInVideo() }),
            wordsWidth: 560, detailLines: 6
        ) {
            Button("Save to the Circuit") { editor.savePlanToCircuit(question) }
                .help(PlanWording.saveHelp)
                .accessibilityIdentifier("planQuestion.save")
        }
        .onAppear { AccessibilityNotification.Announcement("\(title). \(words)").post() }
    }
}
