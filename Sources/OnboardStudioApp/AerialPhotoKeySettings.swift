import MediaKit
import ProjectModel
import SwiftUI

/// Settings' groups for the publishers of aerial photos that want a key of the driver's own, and for the companies
/// whose satellite pictures edges can be measured on where there is no open photo (#942).
struct AerialPhotoKeySettings: View {
    var body: some View {
        Section {
            ForEach(AerialPhotoSource.keyed.filter { $0.measuringOnly == nil }) {
                AerialPhotoKeyRow(source: $0).id(Self.anchor($0.id))
            }
        } header: {
            Text("Keys for Aerial Photos")
        } footer: {
            Text(
                "These publishers give their photos to anybody with a free key of their own. A key is kept in this "
                    + "Mac's keychain and is not shown again. It goes to its own publisher and nowhere else."
            )
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        Section {
            ForEach(AerialPhotoSource.measuring) { AerialPhotoKeyRow(source: $0).id(Self.anchor($0.id)) }
        } header: {
            Text("Keys for Satellite Pictures")
        } footer: {
            Text(
                "Where nobody has an open aerial photo of a circuit, its track edges can be measured on a "
                    + "satellite picture from one of these companies. With both keys entered, \(first) is asked "
                    + "first. This is for your own non-commercial use, under the terms of your own account. A picture "
                    + "is asked for when you click Get Satellite Picture in Track Edges… and never by itself, and it "
                    + "is not kept. One circuit takes at most \(most.formatted()) requests each time, and they count "
                    + "against your account. The edges stay in your own track library and projects: an exported track "
                    + "definition leaves them out."
            )
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("settings.satelliteKeys")
        }
    }

    private var first: String { AerialPhotoSource.measuring.first?.place ?? "" }
    private var most: Int { AerialPhotoSource.measuring.compactMap(\.measuringOnly?.mostRequests).max() ?? 0 }

    static func anchor(_ source: String) -> String { "aerialKey.\(source)" }
}

extension View {
    /// Brings the key a circuit's card asked for into view, whether Settings was open or not.
    func showsWantedKey(in form: ScrollViewProxy) -> some View {
        onChange(of: AerialPhotoKeys.shared.wanted, initial: true) { _, wanted in
            guard let wanted else { return }
            Task { @MainActor in
                form.scrollTo(AerialPhotoKeySettings.anchor(wanted), anchor: .center)
            }
        }
    }
}

/// One publisher: the field for the key, how the key stands, and what entering it means.
private struct AerialPhotoKeyRow: View {
    let source: AerialPhotoSource
    /// What is being typed. It is emptied as soon as it is kept, so no key is ever read back out of the field.
    @State private var typed = ""
    @FocusState private var isFocused: Bool
    @Environment(\.appearsActive) private var appearsActive
    private var keys: AerialPhotoKeys { .shared }

    var body: some View {
        let (hasKey, standing) = (keys.hasKey(for: source), keys.standing(of: source))
        VStack(alignment: .leading, spacing: 6) {
            SecureField(source.place, text: $typed, prompt: Text(hasKey ? "A key is entered" : "Paste your key"))
                .focused($isFocused)
                .onSubmit { check() }
                .onChange(of: isFocused) { if !isFocused { keep() } }
                .accessibilityLabel("Key for \(source.pictures)")
                .accessibilityHint(hasKey ? "A key is entered. Type another to replace it." : "")
                .accessibilityIdentifier(id("field"))
            HStack(alignment: .firstTextBaseline) {
                AerialPhotoKeyStanding(source: source, hasKey: hasKey, standing: standing)
                    .accessibilityIdentifier(id("standing"))
                Spacer()
                Button("Check Key") { check() }
                    .disabled(!hasKey && typed.isEmpty || standing == .checking)
                    .help("Ask the \(source.publisher) whether it takes this key")
                    .accessibilityLabel("Check Key for \(source.place)")
                    .accessibilityIdentifier(id("check"))
                Button("Remove Key") {
                    typed = ""
                    keys.remove(for: source)
                }
                .disabled(!hasKey)
                .help("Take the key out of this Mac's keychain. Undo does not bring it back.")
                .accessibilityLabel("Remove Key for \(source.place)")
                .accessibilityIdentifier(id("remove"))
            }
            if let need = source.key {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sent(need)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let company = source.measuringOnly {
                        Link("Get a key from \(company.company)", destination: need.page)
                            .accessibilityIdentifier(id("page"))
                        Link("Read \(company.company)'s terms", destination: company.terms)
                            .accessibilityIdentifier(id("terms"))
                    } else {
                        Link("Get a free key from the \(source.publisher)", destination: need.page)
                            .accessibilityIdentifier(id("page"))
                    }
                }
                .font(.caption)
            }
        }
        // Closing the window is no reason to lose what was typed.
        .onDisappear { keep() }
        .onChange(of: isAskedFor, initial: true) {
            guard isAskedFor else { return }
            Task { @MainActor in
                isFocused = true
                keys.wanted = nil
            }
        }
    }

    private func sent(_ need: AerialPhotoSource.KeyNeed) -> String {
        source.measuringOnly == nil
            ? "A box around a circuit in \(source.place) and this key are sent to the \(source.publisher), "
                + "which can tie them to \(need.holder)."
            : "The squares of the map round a circuit and this key are sent to \(source.place), which can tie them to "
                + "\(need.holder)."
    }

    /// A card wants this key and the window is in front. A window that is still opening chooses where its cursor goes
    /// when it comes to the front, and would take it back.
    private var isAskedFor: Bool { keys.wanted == source.id && appearsActive }

    private func id(_ part: String) -> String { "settings.aerialKey.\(source.place).\(part)" }

    private func keep() {
        if keys.enter(typed, for: source) { typed = "" }
    }

    private func check() {
        keep()
        Task {
            await keys.check(source)
            AccessibilityNotification.Announcement(
                AerialPhotoKeyStanding.words(
                    for: source, hasKey: keys.hasKey(for: source), standing: keys.standing(of: source))
            ).post()
        }
    }
}

/// How a key stands, in words beside its field.
private struct AerialPhotoKeyStanding: View {
    let source: AerialPhotoSource
    let hasKey: Bool
    let standing: AerialPhotoKeys.Standing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            switch standing {
            case .checking: ProgressView().controlSize(.mini)
            case .works: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .refused, .spent, .notRead, .notKept, .notRemoved:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .unchecked, .unanswered: EmptyView()
            }
            Text(Self.words(for: source, hasKey: hasKey, standing: standing))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.words(for: source, hasKey: hasKey, standing: standing))
        .accessibilityAddTraits(.isStaticText)
    }

    static func words(for source: AerialPhotoSource, hasKey: Bool, standing: AerialPhotoKeys.Standing) -> String {
        switch standing {
        case .unchecked: hasKey ? "Not checked yet." : "No key is entered."
        case .checking: "Checking the key…"
        case .works: "The key works."
        case .refused: "This key was refused. A new one can take some minutes to begin to work."
        case .spent: "Your account has no requests left for now. The key is not at fault."
        case .unanswered: "No answer, so the key could not be checked. Try again later."
        case .notRead: "The keychain did not give the key, so nobody was asked. Unlock it or let the app use the key."
        case .notKept: "The keychain did not take the key, so nothing has changed."
        case .notRemoved: "The keychain did not let go of the key, so it is still entered."
        }
    }
}
