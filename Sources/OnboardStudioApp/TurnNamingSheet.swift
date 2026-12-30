import ProjectModel
import SwiftUI
import TelemetryKit

/// Which circuit and configuration to name the turns of, and the session whose best lap they are
/// named on.
struct TurnNamingRequest: Identifiable {
    let id = UUID()
    /// `LogbookFilter.circuitKey`: the circuit and its configuration (#549).
    let key: String
    let title: String
    let entry: LogbookEntry
}

/// Naming a circuit's turns from its card in the Logbook (#550), and setting them (#794).
///
/// Turn names could only be typed in a project's inspector, in a collapsed list reading Corner 1,
/// Corner 2…, with nothing to show which corner a field was. Here the circuit is drawn from its
/// best lap with each turn on the map, the field being typed in lights its turn, and the names are
/// kept on the circuit, where the Logbook's Trends, goals, plans and Coaching read them. They are
/// pinned to that lap's bends (#548), so they stay on their turns on every lap.
///
/// A turn the laps do not find — a fast kink the circuit still numbers — is added by clicking the
/// line, and one found in the wrong place is dragged along it; from then on the list is the
/// circuit's turns, and every session here is measured at them (`TurnEditor`).
struct TurnNamingSheet: View {
    let request: TurnNamingRequest
    /// The session's file, read off the main thread; `nil` when it cannot be found or read.
    let load: () async -> TelemetrySession?
    /// The names as they were, from the circuit's track definition.
    let pinned: [TurnName]
    let legacy: [String]
    /// Whether `pinned` are the circuit's turns, set by hand before.
    let setByHand: Bool
    /// The turn names to keep for the circuit, and whether they are its turns, given on Done.
    let save: ([TurnName], Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager

    @State private var phase = Phase.loading
    @State private var editor: TurnEditor?
    /// The corners the laps find, which Done names when no turn was added or moved.
    @State private var found: [Corner] = []
    @State private var zoom = 1.0
    @FocusState private var focused: TurnEditor.Turn.ID?
    @FocusState private var mapFocused: Bool

    enum Phase { case loading, unreadable, noLap, ready }

    /// How tall the map and the list are: as much as lets the sheet fit a Logbook at its default
    /// 1000 × 620 under its toolbar, with the explanation and the buttons. 324 since the
    /// explanation gained a line on adding and moving turns (#819).
    static let contentHeight: CGFloat = 324

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Name the Turns").font(.title2)
            Text(explanation).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            content
            HStack {
                if phase == .ready, let editor {
                    Button("Add Turn") {
                        editor.addTurnAfterSelected()
                        mapFocused = true
                    }
                    .help("Adds a turn halfway to the next one; the arrow keys then move it along the track")
                    .accessibilityIdentifier("turns.add")
                    Button("Number the Following Turns from Here") { numberOn(editor) }
                        .disabled(numbering(editor, from: editor.index(of: editor.selected)) == nil)
                        .help("Calls the turns after the selected one 4, 5, 6… after a 3 or a 3a")
                        .accessibilityIdentifier("turns.numberOn")
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    editor?.forgetUndo()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("turns.cancel")
                Button("Done", action: commit).keyboardShortcut(.defaultAction)
                    .disabled(phase != .ready)
                    .accessibilityIdentifier("turns.done")
            }
        }
        .padding(20)
        .frame(width: 860)
        .task { await read() }
    }

    private var explanation: String {
        let when = request.entry.date.map { " on \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
        // How to add and move a turn stands here whether or not there are turns yet (#819).
        return "\(request.title), as your best lap here\(when) drove it. Type what the circuit calls each "
            + "turn — 3a and the like; a name stays with its turn on every lap and every visit, and a turn left "
            + "blank is not one of the circuit's turns. To add a turn the laps missed, click the line where the "
            + "dashed ring shows under the pointer. Drag a turn along the line, or select it and press the arrow "
            + "keys, to move it; right-click one you added to remove it."
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Reading the lap…").frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .unreadable:
            ContentUnavailableView(
                "The Lap Cannot Be Read", systemImage: "doc.questionmark",
                description: Text(
                    "The file of the best session here is not where the logbook has it. Find it, or add the "
                        + "session again, to name the turns on its lap.")
            )
            .frame(minHeight: Self.contentHeight)
        case .noLap:
            ContentUnavailableView(
                "No Lap to Draw", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                description: Text(
                    "The best session here has no complete lap with a GPS trace to place turns on.")
            )
            .frame(minHeight: Self.contentHeight)
        case .ready:
            if let editor { ready(editor) }
        }
    }

    private func ready(_ editor: TurnEditor) -> some View {
        HStack(alignment: .top, spacing: 16) {
            // The sheet has to fit the Logbook at its default 620 points: the note that the turns
            // are set sits on the map, so setting them does not push the buttons off the bottom.
            TurnMap(editor: editor, zoom: $zoom, isFocused: $mapFocused)
                .frame(width: 480, height: Self.contentHeight)
                .overlay(alignment: .bottomLeading) {
                    if editor.setByHand {
                        Label("Every session here is measured at these turns.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                            .padding(6)
                            .accessibilityIdentifier("turns.setByHand")
                    }
                }
            ScrollViewReader { scroller in
                ScrollView {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                        // The two words are two things: a corner is a bend found on the lap, a turn
                        // is what the circuit calls it. Unheaded, a sheet called Turns whose every
                        // row said Corner read as one thing under two names (#671).
                        GridRow {
                            Text("Found on the lap").gridCellColumns(2)
                            Text("The circuit's turn")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        ForEach(Array(editor.turns.enumerated()), id: \.element.id) { index, turn in
                            row(turn, number: index + 1, editor: editor).id(turn.id)
                        }
                    }
                    .padding(.trailing, 4)
                }
                .frame(height: Self.contentHeight)
                .overlay {
                    if editor.turns.isEmpty {
                        ContentUnavailableView(
                            "No Turns Yet", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                            description: Text("The laps find no corners here. Click the line to add a turn."))
                    }
                }
                .onChange(of: editor.selected) { _, selected in
                    if let selected { withAnimation { scroller.scrollTo(selected) } }
                }
            }
        }
        .onChange(of: focused) { _, focused in
            if let focused { editor.selected = focused }
        }
    }

    private func row(_ turn: TurnEditor.Turn, number: Int, editor: TurnEditor) -> some View {
        let isSelected = editor.selected == turn.id
        let name = turn.found.map { "Corner \($0)" } ?? "Added"
        return GridRow {
            Text(name)
                .foregroundStyle(isSelected ? Color.accentColor : turn.isAdded ? .secondary : .primary)
            Text(editor.direction(of: turn)).foregroundStyle(.secondary)
            TextField(name, text: label(of: turn.id, in: editor), prompt: Text(turn.placeholder))
                .fieldUndo()
                .labelsHidden()
                .frame(width: 120)
                .focused($focused, equals: turn.id)
                .accessibilityLabel("\(spokenName(of: turn, number: number, editor: editor)) name")
                .accessibilityIdentifier("turns.name.\(number)")
                .contextMenu {
                    Button("Number the Following Turns from Here") { numberOn(editor, from: number - 1) }
                        .disabled(numbering(editor, from: number - 1) == nil)
                    if turn.isAdded {
                        Button("Remove Turn") { editor.remove(turn.id) }
                    }
                }
        }
    }

    /// What VoiceOver calls a turn's field: its corner on the lap, or, for one the driver added,
    /// the turn it comes after — two added turns are not both "Added".
    private func spokenName(of turn: TurnEditor.Turn, number: Int, editor: TurnEditor) -> String {
        if let found = turn.found { return "Corner \(found)" }
        guard number > 1 else { return "Added turn before the others" }
        let before = editor.turns[number - 2]
        let label = before.label.trimmingCharacters(in: .whitespaces)
        return "Added turn after \(label.isEmpty ? before.placeholder : label)"
    }

    /// The name field of the turn `id`, kept by the turn and not by its place in the list, which
    /// changes as turns are added and moved.
    private func label(of id: TurnEditor.Turn.ID, in editor: TurnEditor) -> Binding<String> {
        Binding(
            get: { editor.turns.first { $0.id == id }?.label ?? "" },
            set: { editor.setLabel($0, of: id) })
    }

    private func numbering(_ editor: TurnEditor, from index: Int?) -> [String]? {
        index.flatMap { CornerNaming.numbering(editor.turns.map(\.label), from: $0) }
    }

    private func numberOn(_ editor: TurnEditor) { numberOn(editor, from: editor.index(of: editor.selected)) }

    private func numberOn(_ editor: TurnEditor, from index: Int?) {
        guard let numbered = numbering(editor, from: index) else { return }
        for (turn, label) in zip(editor.turns, numbered) { editor.setLabel(label, of: turn.id) }
    }

    private func read() async {
        guard let session = await load() else {
            phase = .unreadable
            return
        }
        guard let best = LapDeltas.sessionBest(in: session), let profile = LapProfile(lap: best, in: session),
            let path = CornerDetector.Path(profile: profile, step: 5)
        else {
            phase = .noLap
            return
        }
        // The same lap and the same corners the logbook reads the session's corners from, as the
        // laps find them: the turns set by hand are placed on it from `pinned`.
        found = session.detectedCorners(of: profile)
        let editor = TurnEditor(path: path, found: found, pinned: pinned, legacy: legacy, setByHand: setByHand)
        editor.undoManager = undoManager
        self.editor = editor
        phase = .ready
    }

    private func commit() {
        guard let editor else { return }
        let result = editor.result(found: found)
        editor.forgetUndo()
        save(result.names, result.setByHand)
        dismiss()
    }
}
