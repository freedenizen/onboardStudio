import AppKit
import ProjectModel
import SwiftUI

/// The session's other loggers (#841): files of the same drive kept with it, an ECU's beside the
/// GPS logger's, which count for nothing in its figures. Each can be shown in the Finder or taken
/// off the session, a step of Undo named for the file.
struct SessionOtherLoggers: View {
    let entry: LogbookEntry
    let save: (LogbookEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Other Loggers").font(.subheadline.weight(.semibold))
            ForEach(entry.furtherFiles, id: \.contentHash) { file in
                let name = URL(fileURLWithPath: file.path).lastPathComponent
                HStack(spacing: 6) {
                    Image(systemName: "doc.text").foregroundStyle(.secondary).accessibilityHidden(true)
                    // The name gives way, not the buttons: at the detail's first width a long name
                    // broke Show in Finder over two lines (#870). Its whole name is in the help tag.
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityIdentifier("logbook.otherLogger.\(name)")
                        .help(
                            "\(name): kept with this session as another logger of the same drive, not a session "
                                + "of its own")
                    Spacer(minLength: 8)
                    Button("Show in Finder") {
                        if let url = file.resolve() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    .buttonStyle(.link)
                    .fixedSize()
                    .disabled(file.resolve() == nil)
                    .help(
                        file.resolve() == nil
                            ? "The file is not where the logbook last saw it" : "Show \(name) in the Finder"
                    )
                    .accessibilityLabel("Show \(name) in Finder")
                    .accessibilityIdentifier("logbook.otherLogger.show.\(name)")
                    Button("Remove from Session") {
                        var changed = entry
                        changed.furtherFiles.removeAll { $0.contentHash == file.contentHash }
                        save(changed)
                    }
                    .buttonStyle(.link)
                    .fixedSize()
                    .help("No longer keep \(name) with this session. The file itself is not touched")
                    .accessibilityLabel("Remove \(name) from Session")
                    .accessibilityIdentifier("logbook.otherLogger.remove.\(name)")
                }
                .font(.callout)
            }
        }
    }
}
