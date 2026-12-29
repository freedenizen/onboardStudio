import ProjectModel
import SwiftUI

/// Above the preview while Getting Started has a step left (#451): what comes next, with its
/// button. Once a video and its data were in, the window showed the picture and nothing drawn on
/// it, and the checklist that said gauges came next was the last section of the project's
/// inspector — below the fold, and replaced by the new input's inspector the moment it was added.
/// An empty project has the welcome in the preview instead, which says the first step.
struct NextStepBar: View {
    @Bindable var editor: EditorModel
    @AppStorage(Preferences.showGettingStarted.key) private var show = true

    private var next: GettingStartedStep? { editor.gettingStartedSteps.first { !$0.done } }

    var body: some View {
        if show, !editor.project.inputs.isEmpty, let step = next {
            PromptBar(
                symbol: "arrow.forward.circle.fill", title: "Next step: \(step.title)", detail: step.detail,
                identifier: "nextStep",
                close: .init(
                    name: "Hide Getting Started",
                    help: "Hide Getting Started; Help ▸ Show Getting Started brings it back",
                    identifier: "nextStep.hide", action: { show = false })
            ) {
                StepButtons(editor: editor, step: step, identifier: "nextStep.action")
                Button("Show All Steps") {
                    editor.deselectAll()
                    editor.showInspector = true
                }
                // Whole, beside a step with two buttons of its own: the words give way.
                .fixedSize()
                .help("The Getting Started checklist, first in the video's inspector")
                .accessibilityIdentifier("nextStep.showAll")
            }
        }
    }
}
