import ProjectModel
import SwiftUI

/// Map Attributes… on a file an import just put in the Logbook (#932): where the report says a session
/// was added is where its channels are found to have no names.
struct MapAddedSessionButton: View {
    /// As it was added; the car may have been given in the report since.
    let added: LogbookEntry
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Map Attributes…", systemImage: "tablecells", action: open)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Map Attributes: say which columns of this file its attributes are read from")
            .accessibilityLabel("Map Attributes of \(URL(fileURLWithPath: added.file.path).lastPathComponent)")
            .accessibilityIdentifier("trackday.mapAttributes")
    }

    func open() {
        AttributeMappingWindow.open(openWindow, entry: LogbookModel.shared.entry(id: added.id) ?? added)
    }
}

/// The row of a session's detail that says its attributes are mapped, by itself or by its car (#932);
/// nothing for one read as its file says, or with the mapping for all sessions alone.
struct SessionMappingRow: View {
    let entry: LogbookEntry
    private var model = LogbookModel.shared
    @Environment(\.openWindow) private var openWindow

    init(entry: LogbookEntry) { self.entry = entry }

    var body: some View {
        if let text = Self.text(own: entry.ownMapping, ofCar: model.mappings.ownTable(ofCar: entry.car)) {
            GridRow(alignment: .firstTextBaseline) {
                Text("Attributes").foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(text).accessibilityIdentifier("logbook.detail.attributes")
                    Button("Map Attributes…") { AttributeMappingWindow.open(openWindow, entry: entry) }
                        .buttonStyle(.link)
                        .help("Say which columns of the file each attribute is read from")
                        .accessibilityIdentifier("logbook.detail.mapAttributes")
                }
            }
        }
    }

    /// "2 mapped for this session, 3 for its car".
    static func text(own: AttributeMappingTable, ofCar: AttributeMappingTable) -> String? {
        switch (own.rows.count, ofCar.rows.count) {
        case (0, 0): nil
        case (let own, 0): "\(own) mapped for this session"
        case (0, let car): "\(car) mapped for its car"
        case (let own, let car): "\(own) mapped for this session, \(car) for its car"
        }
    }
}
