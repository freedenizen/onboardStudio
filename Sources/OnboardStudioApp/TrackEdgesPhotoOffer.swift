import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Track Edges… with no photo to show them on: why, and the button that gets one, or that asks for a satellite
/// picture on the driver's own account where nobody has an open photo (#942).
struct TrackEdgesPhotoOffer: View {
    let circuit: Circuit
    let get: () async -> String?
    /// Gets the picture and shows the edges on it, which takes this view's place.
    let getPicture: () -> Void
    let isGettingPicture: Bool
    /// Why there was no picture.
    let pictureProblem: String?
    @State private var problem: String?

    private var keys: AerialPhotoPlan.Keys { AerialPhotoKeys.shared.known }
    private var record: AerialPhotoRecord? { AerialPhotos.shared.records[circuit.id] }
    /// Nobody who gives open photos has one.
    private var isSatellite: Bool { AerialPhotoPlan.mayMeasureOnSatellite(at: circuit, record: record) }

    var body: some View {
        ContentUnavailableView {
            Label(isSatellite ? "No Open Aerial Photo" : "No Aerial Photo Yet", systemImage: "photo")
        } description: {
            Text((isSatellite ? pictureProblem : problem) ?? explanation)
                .accessibilityIdentifier("edges.noPhoto")
        } actions: {
            if isGettingPicture {
                ProgressView("Getting the satellite picture…").controlSize(.small)
            } else if AerialPhotos.shared.underWay.contains(circuit.id) {
                ProgressView("Getting the aerial photo…").controlSize(.small)
            } else if isSatellite {
                satelliteButtons
            } else {
                photoButtons
            }
        }
    }

    private var explanation: String {
        isSatellite
            ? AerialPhotoPlan.measuringOffer(at: circuit, record: record, keys: keys)
            : AerialPhotoPlan.whyNoPhoto(of: circuit, record: record, keys: keys)
    }

    @ViewBuilder private var photoButtons: some View {
        if !AerialPhotoPlan.askable(at: circuit, keys: keys, byHand: true).isEmpty {
            Button("Get Aerial Photo") {
                problem = nil
                Task { problem = await get() }
            }
            .accessibilityIdentifier("edges.getPhoto")
        }
        if let key = AerialPhotoPlan.keyWanted(at: circuit, record: record, keys: keys) {
            AerialPhotoKeyButton(key: key)
        }
    }

    @ViewBuilder private var satelliteButtons: some View {
        if !AerialPhotoPlan.measuringSources(at: circuit, record: record, keys: keys).isEmpty {
            Button("Get Satellite Picture", action: getPicture)
                .help("Asks for a picture to measure the edges on, and to put them right over, while this is open")
                .accessibilityIdentifier("edges.getPicture")
        }
        if let key = AerialPhotoPlan.measuringKeyWanted(at: circuit, record: record, keys: keys) {
            AerialPhotoKeyButton(key: key)
        }
    }
}

/// The credits a company's terms want beside its picture, each a link, and how the edges on it stand.
struct SatelliteCredit: View {
    let company: AerialPhotoSource.MeasuringOnly
    let standing: String?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(company.credits) { Link($0.words, destination: $0.link) }
            if let standing { Text("· \(standing)") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edges.source")
    }
}

/// A company's logo on its picture, which its terms ask for beside the credits (#942): as the company draws it on its own
/// maps, white with an outline to be read over any ground, and a link to its page. Nothing is laid under it and
/// nothing changes its colours.
struct SatelliteLogo: View {
    let company: AerialPhotoSource.MeasuringOnly

    var body: some View {
        // With no image there is nothing to find by the identifier, and the UI test fails.
        if let logo = NSImage(named: company.logo) {
            Link(destination: company.home) {
                Image(nsImage: logo).renderingMode(.original).resizable().scaledToFit().frame(height: 20)
            }
            .help("Open \(company.company)'s website")
            .accessibilityLabel(company.company)
            .accessibilityIdentifier("edges.logo")
            .padding(10)
        }
    }
}

/// Keeps the system from writing a picture of the window it is in: macOS keeps one of each window, to show while an
/// app opens again, and a satellite picture is not to be kept (#942).
struct NoWindowSnapshot: NSViewRepresentable {
    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.disableSnapshotRestoration()
        }
    }

    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}
}
