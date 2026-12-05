import ProjectModel
import SwiftUI

/// Which of the circuit's configurations a session drove (#549): the club course, the long
/// course. A session is filed under one from where its turns are when it is added, if the circuit
/// has configurations with named turns; this is where the driver says so, or corrects it. Moving a
/// session moves its laps to that configuration's personal best, Trends, goals and plan.
/// Belongs inside a `Grid`: its body is one row.
struct SessionConfigurationField: View {
    let entry: LogbookEntry
    /// The configurations already named at this circuit, to choose without retyping.
    let known: [String]
    let save: (LogbookEntry) -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    /// A route between two points: a layout of the circuit.
    static let symbol = "point.topleft.down.to.point.bottomright.curvepath"

    /// What a configuration is, for the label and the field alike (#791).
    static let help =
        "The layout of the circuit driven, such as Club Course: each layout counts as a circuit of its own. "
        + "Empty for the usual layout."

    private var others: [String] { known.filter { $0 != (entry.configuration ?? "") } }

    var body: some View {
        // Only for laps at a circuit: a configuration is a layout of one, and a course timed in
        // runs is a layout of its own (#552).
        if entry.course == nil, !LogbookFilter.venueKey(of: entry).isEmpty { row }
    }

    private var row: some View {
        GridRow {
            // On the label as well as the field: the one field in the detail whose word does not
            // explain itself (#791).
            Text("Configuration").foregroundStyle(.secondary).help(Self.help)
            HStack(spacing: 4) {
                TextField("Configuration", text: $name, prompt: Text("The usual layout")).labelsHidden()
                    .focused($focused)
                    .onSubmit(commit)
                    .onAppear(perform: load)
                    .onChange(of: entry.id) { load() }
                    .onChange(of: entry.configuration) { load() }
                    .onChange(of: focused) { old, new in if old, !new { commit() } }
                    // Another session chosen: to this session, not the next (#758).
                    .onDisappear(perform: commit)
                    .help(Self.help)
                    .accessibilityLabel("Configuration")
                    .accessibilityIdentifier("logbook.detail.configuration")
                if !others.isEmpty || entry.configuration != nil {
                    Menu {
                        ForEach(others, id: \.self) { known in
                            Button(known) { choose(known) }
                        }
                        if entry.configuration != nil {
                            if !others.isEmpty { Divider() }
                            Button("The Usual Layout") { choose("") }
                        }
                    } label: {
                        Label(
                            "Configurations at This Circuit",
                            systemImage: Self.symbol)
                    }
                    .labelStyle(.iconOnly).fixedSize()
                    .help("A configuration already named at this circuit")
                    .accessibilityIdentifier("logbook.detail.configuration.known")
                }
            }
        }
    }

    private func load() { name = entry.configuration ?? "" }

    private func choose(_ known: String) {
        name = known
        commit()
    }

    private func commit() {
        var changed = entry
        let cleaned = CircuitKey.cleaned(name)
        changed.configuration = cleaned.isEmpty ? nil : cleaned
        if changed != entry { save(changed) }
    }
}
