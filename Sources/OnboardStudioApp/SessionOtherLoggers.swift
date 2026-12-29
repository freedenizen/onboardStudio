import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The session's other loggers (#841): files of the same drive kept with it, an ECU's beside the
/// GPS logger's, which count for nothing in its figures. Each says whether it is lined up with the session's
/// own file, and so read with it (#936), and can be lined up, shown in the Finder or taken off the session.
struct SessionOtherLoggers: View {
    let entry: LogbookEntry
    let save: (LogbookEntry) -> Void
    private var model = LogbookModel.shared

    init(entry: LogbookEntry, save: @escaping (LogbookEntry) -> Void) {
        self.entry = entry
        self.save = save
    }

    var body: some View {
        let adding = model.loggers.adding[entry.id] ?? []
        if !entry.furtherFiles.isEmpty || !adding.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Other Loggers").font(.subheadline.weight(.semibold))
                ForEach(entry.furtherFiles, id: \.contentHash) { file in
                    SessionLoggerRow(entry: entry, file: file) {
                        var changed = entry
                        changed.furtherFiles.removeAll { $0.contentHash == file.contentHash }
                        save(changed)
                    }
                }
                ForEach(adding, id: \.self) { name in
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Reading \(name)…").lineLimit(1).truncationMode(.middle)
                    }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// One of them: its name and what can be done with the file, then how it is lined up.
private struct SessionLoggerRow: View {
    let entry: LogbookEntry
    let file: LogbookEntry.SourceFile
    let remove: () -> Void
    private var model = LogbookModel.shared
    @Environment(\.undoManager) private var undoManager

    init(entry: LogbookEntry, file: LogbookEntry.SourceFile, remove: @escaping () -> Void) {
        self.entry = entry
        self.file = file
        self.remove = remove
    }

    private var name: String { URL(fileURLWithPath: file.path).lastPathComponent }
    private var key: SessionLogger { SessionLogger(file, of: entry) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            fileRow
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if model.loggers.liningUp.contains(key) {
                    ProgressView().controlSize(.small)
                    Text("Lining up…").foregroundStyle(.secondary)
                        .accessibilityLabel("Lining up \(name)")
                } else {
                    Text(words)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        // Which file it is of is on the line above, which VoiceOver may not have read.
                        .accessibilityLabel("\(name): \(words)")
                        .accessibilityIdentifier("logbook.otherLogger.lineUp.\(name)")
                }
                Spacer(minLength: 8)
                LoggerLineUpMenu(entry: entry, file: file, undo: undoManager)
                    .controlSize(.small)
                    .fixedSize()
                    .help("Slide this file along until a channel both files recorded reads the same")
                    .accessibilityLabel("Line Up \(name) with…")
                    .accessibilityIdentifier("logbook.otherLogger.lineUpWith.\(name)")
            }
            .font(.caption)
        }
        .task(id: model.loggerBasis(for: file, of: entry)) { await model.findChoices(for: file, of: entry) }
    }

    private var words: String { file.lineUpWords(after: model.loggers.failed[key]) }

    private var fileRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.text").foregroundStyle(.secondary).accessibilityHidden(true)
            // The name gives way, not the buttons: at the detail's first width a long name
            // broke Show in Finder over two lines (#870). Its whole name is in the help tag.
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("logbook.otherLogger.\(name)")
                .help("\(name): kept with this session as another logger of the same drive, not a session of its own")
            Spacer(minLength: 8)
            Button("Show in Finder") {
                if let url = file.resolve() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            .buttonStyle(.link)
            .fixedSize()
            .disabled(file.resolve() == nil)
            .help(
                file.resolve() == nil ? "The file is not where the logbook last saw it" : "Show \(name) in the Finder"
            )
            .accessibilityLabel("Show \(name) in Finder")
            .accessibilityIdentifier("logbook.otherLogger.show.\(name)")
            Button("Remove from Session", action: remove)
                .buttonStyle(.link)
                .fixedSize()
                .help("No longer keep \(name) with this session. The file itself is not touched")
                .accessibilityLabel("Remove \(name) from Session")
                .accessibilityIdentifier("logbook.otherLogger.remove.\(name)")
        }
        .font(.callout)
    }
}

/// **Line Up with…** for a session's other logger (#936): the channels both files recorded, on its row and in the
/// Session menu, where it is named for the file.
struct LoggerLineUpMenu: View {
    let entry: LogbookEntry
    let file: LogbookEntry.SourceFile
    /// The Logbook window's.
    let undo: UndoManager?
    var namesFile = false
    private var model = LogbookModel.shared

    init(entry: LogbookEntry, file: LogbookEntry.SourceFile, undo: UndoManager?, namesFile: Bool = false) {
        self.entry = entry
        self.file = file
        self.undo = undo
        self.namesFile = namesFile
    }

    private var key: SessionLogger { SessionLogger(file, of: entry) }
    private var name: String { URL(fileURLWithPath: file.path).lastPathComponent }

    var body: some View {
        Menu(namesFile ? "Line Up \(name) with…" : "Line Up with…") {
            switch model.loggers.choices[key]?.result {
            case .roles(let roles):
                Section("Where a channel both files recorded reads the same") {
                    ForEach(roles, id: \.self) { role in
                        Button("By \(role.pickerTitle)") {
                            Task { await model.lineUpLogger(file.contentHash, of: entry.id, by: role, undo: undo) }
                        }
                    }
                }
            case .nothing(let outcome):
                Button(outcome.reason ?? "") {}.disabled(true)
            case nil:
                Button("Reading the Files…") {}.disabled(true)
            }
            Divider()
            Button("Line Up by Hand…") { model.loggers.byHand = LoggerByHandRequest(entry: entry, file: file) }
            if file.lineUp != nil {
                Button("Clear Line-Up") { model.clearLineUp(of: file, on: entry.id, undo: undo) }
            }
        }
        .disabled(model.loggers.liningUp.contains(key))
    }
}
