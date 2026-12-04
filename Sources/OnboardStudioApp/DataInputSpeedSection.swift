import ProjectModel
import SwiftUI
import TelemetryKit

/// What the objects show of speed where the GPS was unsound (#780): left out by default in a
/// project made since, a short stretch bridged and a longer one showing no reading.
extension DataInputInspector {
    @ViewBuilder var unsoundSpeedSection: some View {
        Section {
            Toggle(
                "Leave out speed where the GPS was unsound",
                isOn: Binding(
                    get: { !settings.legacyUnsoundSpeedShown },
                    set: { on in
                        update(on ? "Leave Out Unsound Speed" : "Show Every Speed Reading") {
                            $0.legacyUnsoundSpeedShown = !on
                        }
                    })
            )
            .accessibilityIdentifier("data.leaveOutUnsoundSpeed")
            .help(
                "Gauges, graphs, text and the Stat Card skip the speed recorded where the GPS had no proper fix "
                    + "or a position jumped")
            if !settings.legacyUnsoundSpeedShown {
                SliderField(
                    "Bridge up to", value: field(\.unsoundBridgeSeconds, name: "Change Speed Bridge"), in: 0...10,
                    step: 0.5, scale: .plain(fractionDigits: 1), unit: "s", identifier: "data.unsoundBridge"
                )
                .help(
                    "A stretch this long or shorter runs straight from the speed before it to the speed after; "
                        + "a longer one shows no reading")
            }
        } header: {
            Text("Unsound GPS")
        } footer: {
            Text(unsoundSpeedNote)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("data.unsoundSpeedNote")
        }
    }

    /// What there is to leave out of this file, and what happens to it.
    private var unsoundSpeedNote: String {
        guard let session else { return "" }
        let count = session.unsoundStretches.count
        guard count > 0 else {
            return "The GPS had a proper fix throughout, with no position jumping, so speed shows as recorded."
        }
        let stretches =
            "\(count) stretch\(count == 1 ? "" : "es") where the GPS had no proper fix or a position jumped"
        if settings.legacyUnsoundSpeedShown {
            return "Speed shows every reading, as when this project was saved, \(stretches) included."
        }
        let seconds = max(settings.unsoundBridgeSeconds, 0).formatted(.number.precision(.fractionLength(0...1)))
        return "\(stretches). Up to \(seconds) s, speed runs straight "
            + "across from the readings either side; a longer one shows no reading."
    }
}
