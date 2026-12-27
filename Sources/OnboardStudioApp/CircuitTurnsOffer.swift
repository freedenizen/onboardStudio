import ProjectModel
import SwiftUI

/// **Use the Circuit's Turns** (#794): offered where a project's turns show — its track map and its
/// data file's corners — when the circuit's turns, set or named in the Logbook, are not the ones
/// the project has. A saved project keeps its own until the driver takes the circuit's, as one step
/// of Undo. A file that has its laps from its session takes them by itself (#934).
struct CircuitTurnsOffer: View {
    let editor: EditorModel
    let input: InputID

    var body: some View {
        if let definition = editor.circuitTurns(for: input) {
            VStack(alignment: .leading, spacing: 4) {
                Text(summary(of: definition)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use the Circuit's Turns") { editor.useCircuitTurns(for: input) }
                    .help("Gives this file the turns kept for \(definition.title); Edit ▸ Undo puts its own back")
                    .accessibilityIdentifier("trackMap.useCircuitTurns")
            }
        }
    }

    private func summary(of definition: TrackDefinition) -> String {
        let count = definition.turnNames.isEmpty ? definition.cornerLabels.count : definition.turnNames.count
        let turns = count == 1 ? "1 turn" : "\(count) turns"
        return definition.turnsSetByHand
            ? "\(definition.title) has \(turns) set in the Logbook, which this video does not use yet."
            : "\(definition.title)'s turns are named differently in the Logbook from this video."
    }
}
