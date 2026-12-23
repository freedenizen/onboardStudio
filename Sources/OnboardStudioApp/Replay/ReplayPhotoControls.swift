import SwiftUI

/// The toolbar's switch for the circuit's aerial photo under the road (#918).
struct ReplayPhotoToggle: View {
    let model: ReplayModel

    var body: some View {
        Toggle(isOn: Binding(get: { model.showsPhoto }, set: { model.showsPhoto = $0 })) {
            Label("Aerial Photo", systemImage: "photo")
        }
        .toggleStyle(.button)
        .disabled(model.ground == nil)
        .accessibilityLabel("Aerial Photo")
        .help(
            model.ground == nil
                ? model.whyNoGround ?? "There is no aerial photo of this circuit"
                : "Lay the circuit's aerial photo under the road"
        )
        .accessibilityIdentifier("replay.photo")
    }
}

/// Whose photo the ground is, for as long as it is on show (#918).
struct ReplayPhotoCredit: View {
    let model: ReplayModel

    var body: some View {
        if model.showsPhoto, let credit = model.ground?.credit {
            Text(verbatim: "Aerial photo: \(credit)")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.regularMaterial, in: Capsule())
                .accessibilityIdentifier("replay.photoCredit")
        }
    }
}
