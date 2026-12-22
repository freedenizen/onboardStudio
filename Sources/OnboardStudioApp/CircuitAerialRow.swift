import SwiftUI

/// The circuit card's line about its aerial photo (#918): whose it is and from when, that there is none
/// of the place or none open in the country, or a button to get it.
struct CircuitAerialRow: View {
    /// "Aerial photo: USGS NAIP, 2022"; `nil` before anybody has asked.
    let line: String?
    /// Who the button asks: "the US Geological Survey".
    let asked: String
    /// The photo is on its way, asked for here or by the app: from the click to the answer, the reading of
    /// session files for where the track is included.
    let isGetting: Bool
    /// Asks for the photo and says what went wrong; `nil` when there is one, or no session to go by.
    let get: (() async -> String?)?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let line {
                Label(line, systemImage: "photo")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line)
                    .accessibilityIdentifier("circuit.card.aerial")
            }
            if isGetting {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Getting the aerial photo…").font(.callout).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else if let get {
                Button("Get Aerial Photo", systemImage: "photo") {
                    problem = nil
                    Task { problem = await get() }
                }
                .help("Ask \(asked) for a photo of the circuit from above, for Replay's ground")
                .accessibilityIdentifier("circuit.card.getAerial")
            }
            // Only while there is still something to get: a photo may have come another way since.
            if let problem, get != nil, !isGetting {
                Text(problem).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("circuit.card.aerialProblem")
            }
        }
    }
}
