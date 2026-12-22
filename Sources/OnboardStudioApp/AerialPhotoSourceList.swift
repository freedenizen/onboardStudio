import ProjectModel
import SwiftUI

/// Settings' list of who may be asked for a circuit's aerial photo (#942), by country, each with the credit
/// its licence asks for as a link to the publisher's page.
struct AerialPhotoSourceList: View {
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup("Where the photos come from", isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(AerialPhotoSource.all) { source in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(source.key == nil ? source.place : "\(source.place), with a free key of your own")
                        Link(source.credit, destination: source.creditURL)
                            .accessibilityLabel("\(source.place): \(source.credit)")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
        .accessibilityIdentifier("settings.aerialSources")
    }
}
