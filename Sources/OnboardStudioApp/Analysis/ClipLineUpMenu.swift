import ProjectModel
import SwiftUI

/// The clip being lined up in the window in front, for the menu bar (#929).
struct LineUpCommandContext {
    let model: LapAnalysisModel
    let undo: UndoManager?
}

struct LineUpCommandsKey: FocusedValueKey {
    typealias Value = LineUpCommandContext
}

extension FocusedValues {
    var lineUp: LineUpCommandContext? {
        get { self[LineUpCommandsKey.self] }
        set { self[LineUpCommandsKey.self] = newValue }
    }
}

/// Session ▸ Clip Line-Up: what the controls under the picture do, dimmed until Line Up… has put
/// them there. A submenu, so the Session menu is one row longer and no more.
struct ClipLineUpMenu: View {
    @FocusedValue(\.lineUp) private var lineUp

    var body: some View {
        Menu("Clip Line-Up") {
            ForEach(LineUpStep.Direction.allCases, id: \.self) { way in
                ForEach(LineUpStep.allCases, id: \.self) { step in
                    item(step.label(way), .move(step, way))
                }
                Divider()
            }
            item("Place at Session Start", .placeAtStart)
            item("Match Sound and Movement", .match)
            item("Clear Line-Up", .clear)
        }
        .disabled(lineUp == nil)
    }

    private func item(_ title: String, _ action: LineUpAction) -> some View {
        Button(title) { lineUp?.model.lineUp(action, undo: lineUp?.undo) }
            .disabled(lineUp?.model.canLineUp(action) != true)
    }
}
