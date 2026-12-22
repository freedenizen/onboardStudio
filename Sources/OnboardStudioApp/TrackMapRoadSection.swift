import ProjectModel
import SwiftUI
import TelemetryKit

/// The Track Map inspector's **Road** section (#918): the switch, why it is off where it cannot be on, and how
/// the road looks.
struct TrackMapRoadSection: View {
    let editor: EditorModel
    let inputID: InputID?
    @Binding var params: TrackMapRoadLook
    /// How the road came out the last time it was laid; `nil` until it has been.
    @State private var laid: TrackRoadStanding?

    var body: some View {
        Section("Road") {
            Toggle("Road at its real width", isOn: $params.isOn)
                // One that is on can always be switched off: a template can bring a road to a file without edges.
                .disabled(!standing.isRoad && !params.isOn)
                .help("Draw the track as the tarmac between the circuit's measured edges")
                .accessibilityIdentifier("trackMap.road")
                .task(id: request) { await layRoad() }
            // Where the circuit's edges are at hand, the offer under it says so.
            if !(isMissingEdges && offersEdges) {
                Text(standing.text).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("trackMap.roadNote")
            }
            if let inputID { CircuitEdgesOfferView(editor: editor, input: inputID) }
            if params.isOn {
                ColorPicker("Tarmac", selection: $params.color, supportsOpacity: true)
                NumberField("Least width", value: $params.leastWidth)
                    .help("The narrowest the road is drawn, however small the map, on the scale of Line width")
            }
        }
    }

    private var isMissingEdges: Bool {
        if case .noEdges = standing { return true }
        return false
    }

    private var offersEdges: Bool { inputID.flatMap(editor.circuitEdgesOffer(for:)) != nil }

    private var settings: DataInputSettings? { inputID.flatMap(editor.project.input)?.dataSettings }
    private var session: TelemetrySession? { inputID.flatMap { editor.sessions[$0] } }

    private var standing: TrackRoadStanding {
        let circuit = inputID.flatMap(editor.circuit(for:)).map {
            CircuitKey.title($0.circuit.name, configuration: settings?.configuration)
        }
        // Until it has been laid it is taken to be there, as it nearly always is.
        return TrackRoadStanding(session: session, settings: settings, circuit: circuit) ?? laid
            ?? .road(share: 1, isPartUncertain: false)
    }

    /// What the road is laid from.
    private struct Request: Equatable {
        var input: InputID?
        var laps: Int?
        var edges: TrackEdges?
    }

    private var request: Request {
        Request(input: inputID, laps: session?.lapsFingerprint, edges: settings?.trackEdges)
    }

    /// Lays the road as the map does, off the main thread, to say how much of it there is.
    private func layRoad() async {
        laid = nil
        guard let session, let edges = settings?.trackEdges else { return }
        let standing = await Task.detached(priority: .userInitiated) {
            TrackRoadStanding(TrackRoad(session: session, edges: edges))
        }.value
        if !Task.isCancelled { laid = standing }
    }
}

/// What of a Track Map's look the section changes.
struct TrackMapRoadLook {
    var isOn: Bool
    var color: Color
    var leastWidth: Double
}

extension TrackMapInspector {
    var roadSection: some View {
        TrackMapRoadSection(
            editor: editor, inputID: object.inputID,
            params: Binding(
                get: {
                    TrackMapRoadLook(
                        isOn: params.showRoad, color: Color(params.roadColor), leastWidth: params.roadLeastWidth)
                },
                set: { look in
                    // One control at a time changes, and names its step of Undo.
                    if look.isOn != params.showRoad {
                        update("Road") { $0.showRoad = look.isOn }
                    } else if look.leastWidth != params.roadLeastWidth {
                        update("Road's Least Width") { $0.roadLeastWidth = max(0, look.leastWidth) }
                    } else {
                        update("Tarmac Colour") { $0.roadColor = RGBAColor(look.color) }
                    }
                }))
    }
}
