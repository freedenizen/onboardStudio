import ProjectModel
import SwiftUI
import TelemetryKit

/// Line Up with… in a data file's Synchronization (#562): a second logger — an ECU log with no
/// GPS — slid along until a channel both files recorded reads the same.
struct DataAlignmentRow: View {
    let editor: EditorModel
    let input: Input

    var body: some View {
        // The project's first data file is what the others are lined up with: nothing to show.
        if editor.alignmentReference(for: input.id) != nil {
            switch editor.lineUpChoice(for: input.id) {
            case .ready:
                LineUpMenu(editor: editor, dataID: input.id, showsHelp: true)
                    .accessibilityIdentifier("sync.lineUp")
                Text("For a second logger whose clock disagrees: an ECU log, a CAN logger.")
                    .font(.caption).foregroundStyle(.secondary)
            case .unavailable(let reason):
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// **Line Up with** a data file's channels, one menu wherever it is offered (#865): the file's
/// Synchronization in the inspector, its right-click menu in the sidebar, and the Session menu for
/// the data file selected. With nothing to line up, it is a dimmed item whose help tag says why.
struct LineUpMenu: View {
    /// The project; `nil` in the Session menu while no project is in front.
    let editor: EditorModel?
    /// The data file to line up; `nil` when none is selected.
    let dataID: InputID?
    /// Whether it says what it does in a help tag: on the inspector's button. In a menu the tag
    /// opened over the submenu's first item (#894), so there the submenu's header says it.
    var showsHelp = false

    var body: some View {
        switch choice {
        case .ready(let reference, let roles):
            Menu("Line Up with \(reference.label)") {
                Section("Where a channel both files recorded reads the same") {
                    // Each channel as the rest of the app names it: "Lateral G", "front_brake (CAN bus)".
                    ForEach(roles, id: \.self) { role in
                        Button("By \(role.pickerTitle)") {
                            if let dataID { editor?.lineUp(dataID, with: reference.id, by: role) }
                        }
                    }
                }
            }
            .help(
                showsHelp
                    ? "Slide this file along until a channel both files recorded reads the same — RPM, else speed" : "")
        case .unavailable(let reason):
            Button("Line Up with First Data File") {}
                .disabled(true)
                .help(reason)
        }
    }

    private var choice: EditorModel.LineUpChoice {
        editor?.lineUpChoice(for: dataID)
            ?? .unavailable(reason: "Select a second data file in a project to line it up with the project's first.")
    }
}
