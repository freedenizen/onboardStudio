import ProjectModel
import SwiftUI

/// A dial or a bar that reads past its own scale for much of the session (#789), or an engine speed
/// at the bottom of its scale while the car moves (#817): what it reads,
/// the range of that and the scale, and the window where another column is chosen.
struct OffScaleNotice: View {
    let object: DisplayObject
    let reading: OffScaleReading

    /// The data file the object reads, where its column is chosen.
    private var scope: AttributeMappingScope? {
        object.inputID.map(AttributeMappingScope.input)
    }

    private var noun: String {
        if case .bar = object.kind { return "bar" }
        return "dial"
    }

    private var sentence: String {
        OffScaleWording.inspector(
            noun: noun, attribute: reading.attribute, column: reading.column,
            excursion: reading.excursion, scale: reading.scale)
    }

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .accessibilityHidden(true)
                Text(sentence)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("object.offScale")
            OpenAttributeWindowButton(identifier: "object.offScale.mapAttributes", scope: scope)
                .help("Choose the column of the data file that \(reading.attribute) is read from")
        } header: {
            // At rest while the car moves, without leaving its scale, is the other sign (#817).
            Text(reading.excursion.isPastAnEnd() ? "Reads Past Its Scale" : "Rests While the Car Moves")
        }
    }
}
