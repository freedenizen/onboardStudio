import ProjectModel
import SwiftUI

/// **Use the Circuit's Edges** (#918), beside **Use the Circuit's Turns** and for the same reason: offered
/// where a project's track shows — its map and its data file — when the edges kept for the circuit are not the
/// ones the project has. A file that has its laps from its session takes them by itself (#934).
struct CircuitEdgesOfferView: View {
    let editor: EditorModel
    let input: InputID

    var body: some View {
        if let offer = editor.circuitEdgesOffer(for: input) {
            VStack(alignment: .leading, spacing: 4) {
                Text(offer.text).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("trackMap.circuitEdgesNote")
                Button(offer.action) { editor.useCircuitEdges(for: input) }
                    .help(
                        offer.change == .gone
                            ? "The map draws its line again; Edit ▸ Undo puts the edges back"
                            : "Copies the edges kept for \(offer.circuit) into this video; Edit ▸ Undo puts its "
                                + "own back"
                    )
                    .accessibilityIdentifier("trackMap.useCircuitEdges")
            }
        }
    }
}
