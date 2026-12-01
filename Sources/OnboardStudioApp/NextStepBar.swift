import ProjectModel
import SwiftUI

/// Above the preview while Getting Started has a step left (#451): what comes next, with its
/// button. Once a video and its data were in, the window showed the picture and nothing drawn on
/// it, and the checklist that said gauges came next was the last section of the project's
/// inspector — below the fold, and replaced by the new input's inspector the moment it was added.
/// An empty project has the welcome in the preview instead, which says the first step.
///
/// The step's detail is up to three lines, so the reason gauges draw nothing is not cut off (#755).
/// Beside the buttons it has room for that only in a wide window; in a narrow one the buttons go
/// on a row beneath it, and the words take the bar's width.
///
/// The bar never makes the window bigger. The window's minimum height is its content's, and that
/// is the height each view gives when offered none: a detail fixed at its wrapped height gave its
/// height at the narrowest width it could be offered — a word a line — and the window grew to twice
/// the screen. Bounded by a line limit, the detail is one line when offered no height. Which layout
/// is in use follows the width measured, rather than `ViewThatFits`, which falls back to its last
/// layout when offered nothing and would add the row of buttons to the minimum of a wide window.
struct NextStepBar: View {
    @Bindable var editor: EditorModel
    @AppStorage(Preferences.showGettingStarted.key) private var show = true
    /// The bar's width and its buttons', as last laid out: what decides whether the buttons fit
    /// beside the words.
    @State private var width: CGFloat = .infinity
    @State private var buttonsWidth: CGFloat = 0
    /// Room the words need beside the buttons before they go beneath: three lines of the longest
    /// detail a step has.
    @ScaledMetric(relativeTo: .caption) private var wordsWidth: CGFloat = 380

    private var next: GettingStartedStep? { editor.gettingStartedSteps.first { !$0.done } }

    /// The icon, the spacing and the close button beside the words and the buttons.
    private static let chrome: CGFloat = 90

    private var stacked: Bool { width - buttonsWidth - Self.chrome < wordsWidth }

    var body: some View {
        if show, !editor.project.inputs.isEmpty, let step = next {
            Group {
                if stacked {
                    HStack(alignment: .top, spacing: 10) {
                        icon
                        VStack(alignment: .leading, spacing: 0) {
                            // The gap below the words gives way with them, as text does when the
                            // window is at its least height: fixed, it added its points to the
                            // window's minimum.
                            words(step)
                                .padding(.bottom, 6)
                                .frame(minHeight: 0, alignment: .top)
                            buttons(step)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        hide
                    }
                } else {
                    HStack(spacing: 10) {
                        icon
                        words(step).layoutPriority(1)
                        Spacer(minLength: 8)
                        buttons(step)
                        hide
                    }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            Divider()
        }
    }

    private var icon: some View {
        Image(systemName: "arrow.forward.circle.fill")
            .font(.title3)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
    }

    private func words(_ step: GettingStartedStep) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Next step: \(step.title)").font(.callout.weight(.semibold))
                .accessibilityIdentifier("nextStep.title")
            Text(step.detail).font(.caption).foregroundStyle(.secondary)
                .lineLimit(3)
                .accessibilityIdentifier("nextStep.detail")
                .help(step.detail)
        }
    }

    private func buttons(_ step: GettingStartedStep) -> some View {
        HStack(spacing: 10) {
            StepButtons(editor: editor, step: step, identifier: "nextStep.action")
            Button("Show All Steps") {
                editor.deselectAll()
                editor.showInspector = true
            }
            // Whole, beside a step with two buttons of its own: the words give way.
            .fixedSize()
            .help("The Getting Started checklist, first in the project's inspector")
            .accessibilityIdentifier("nextStep.showAll")
        }
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            buttonsWidth = $0
        }
    }

    private var hide: some View {
        Button {
            show = false
        } label: {
            Image(systemName: "xmark")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Hide Getting Started")
        .help("Hide Getting Started; Help ▸ Show Getting Started brings it back")
        .accessibilityIdentifier("nextStep.hide")
    }
}
