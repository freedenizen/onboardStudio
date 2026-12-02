import SwiftUI

/// A disclosure group whose whole heading opens and folds it, the words as well as the arrow, as
/// a section of the Finder's Get Info window does (#758): one control to VoiceOver and the keyboard,
/// named by its heading and saying whether it is open.
struct HeadingDisclosureStyle: DisclosureGroupStyle {
    /// For the UI tests, on the heading's control.
    var identifier = ""

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    configuration.label
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // One element, which SwiftUI gives the disclosure role: VoiceOver reads the heading and
            // whether it is open, as it does an arrow.
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
            if configuration.isExpanded { configuration.content }
        }
    }
}
