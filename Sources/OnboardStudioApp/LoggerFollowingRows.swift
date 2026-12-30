import ProjectModel
import SwiftUI

/// What the Synchronization of a session's other logger says of its line-up (#936): whether it is the one its session has
/// in the Logbook or this video's own, how it was reached, and the way to the Logbook, where it is changed.
struct LoggerFollowingRows: View {
    let editor: EditorModel
    let input: Input
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let sources = editor.lineUpSources(of: input)
        if !sources.isEmpty, let own = editor.project.ownFile(besideLogger: input.id) {
            let standing = editor.loggerStanding(of: input)
            Picker(
                "Line-Up",
                selection: Binding(get: { standing.source }, set: { editor.chooseLineUp($0, for: input.id) })
            ) {
                ForEach(sources, id: \.self) { Text($0.title).tag($0) }
            }
            // As for Processing's pop-up: the word beside it is no label of its own to some tools (#1028).
            .accessibilityLabel("Line-Up")
            .help(LoggerFollowingWording.help)
            .accessibilityIdentifier("sync.loggerSource")
            Text(LoggerFollowingWording.words(standing, first: own.label))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("sync.loggerSource.words")
            if standing.source == .logbook, let session = input.dataSettings?.joinedLogbookEntryID {
                Button(LineUpInLogbookButton.title) {
                    LogbookModel.shared.loggersRequest = session
                    openWindow(id: LogbookWindow.windowID)
                }
                .help("See the session's other loggers in the Logbook, and line this file up there")
                .accessibilityIdentifier("sync.loggerInLogbook")
            }
        }
    }
}
