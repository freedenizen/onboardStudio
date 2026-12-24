import ProjectModel
import SwiftUI

/// The levels of the Attributes window (#200, #932): the Logbook's — all sessions, a car, a session —
/// and, while a video is open, the video's own under its name.
struct AttributeScopeSidebar: View {
    let place: AttributeWindowPlace
    /// The session the window was opened on, when it was.
    let session: LogbookEntry?
    let editor: EditorModel?
    @Binding var selection: AttributeMappingScope?

    var body: some View {
        List(selection: $selection) {
            Section("Applies to") {
                Label("All Sessions", systemImage: "globe")
                    .tag(AttributeMappingScope.global)
                    .help("Every session, and every video that does not set its own; kept in Settings")
                    .accessibilityIdentifier("attributes.scope.global")
                if let subject = place.subject {
                    row(
                        "This Car", name: subject.car ?? "No car named", systemImage: "car",
                        identifier: "attributes.scope.car"
                    )
                    .foregroundStyle(subject.car == nil ? .secondary : .primary)
                    .help(
                        subject.car == nil
                            ? "Set the session’s car in the Logbook to map the attributes of all its sessions"
                            : "Where this car’s sessions differ from the rest: what its logger is wired to"
                    )
                    .tag(AttributeMappingScope.car)
                    .selectionDisabled(subject.car == nil)
                }
                if let session {
                    row(
                        "This Session", name: session.nameAndTime, systemImage: "flag.checkered",
                        identifier: "attributes.scope.session"
                    )
                    .help("Where this session differs from its car, when it is the exception")
                    .tag(AttributeMappingScope.session)
                }
            }
            if let editor {
                Section(editor.exportBaseName) {
                    Label("This Video", systemImage: "film")
                        .tag(AttributeMappingScope.project)
                        .help("Where this video differs from all sessions")
                        .accessibilityIdentifier("attributes.scope.project")
                    ForEach(editor.project.dataInputs, id: \.id) { input in
                        Label(input.label, systemImage: "waveform.path.ecg")
                            .tag(AttributeMappingScope.input(input.id))
                            .help("Where this file differs from the video, when it is the exception")
                            .accessibilityIdentifier("attributes.scope.input.\(input.label)")
                    }
                }
            }
        }
        .accessibilityIdentifier("attributes.scope")
    }

    /// A level with the name of what it is about beneath, as one element.
    private func row(_ title: String, name: String, systemImage: String, identifier: String) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(title)
                Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(name)")
        .accessibilityIdentifier(identifier)
    }
}

/// The import report of the session of the Logbook the window reads (#932), or why there is none.
struct AttributeSampleReport: View {
    let sample: AttributeSample
    let filter: String
    @Binding var showEverything: Bool

    var body: some View {
        if let session = sample.session {
            ImportReportTable(
                report: session.importReport, gps: session.gpsQuality, filter: filter, showEverything: $showEverything)
        } else {
            unavailable.accessibilityIdentifier("attributes.report.unavailable")
        }
    }

    private var name: String { sample.entry?.nameAndTime ?? "" }

    @ViewBuilder private var unavailable: some View {
        switch sample.state {
        case .reading:
            ProgressView { Text("Reading \(name)…") }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .none:
            ContentUnavailableView(
                "No Session", systemImage: "flag.checkered",
                description: Text(
                    "The import report says what became of each column of a session’s file. No session in the "
                        + "Logbook is in this car yet."))
        case .missing:
            ContentUnavailableView(
                "File Not Found", systemImage: "questionmark.folder",
                description: Text(
                    "The file of \(name) is not where it was, so there is no saying what became of its columns. "
                        + "Put it back, or connect the disk it is on, and open this window again."))
        case .unreadable, .ready:
            ContentUnavailableView(
                "File Not Read", systemImage: "exclamationmark.triangle",
                description: Text(
                    sample.state == .ready
                        ? "The file of \(name) cannot be read with the mapping set for it. Clear or change it in "
                            + "the Attributes view."
                        : "The file of \(name) is there and could not be read."))
        }
    }
}

/// The sessions being read again for a mapping that changed (#931), at the foot of the Attributes window
/// and of the Logbook's list, and those that could not be.
struct MappingReadingBar: View {
    private var model = LogbookModel.shared

    var body: some View {
        let queue = model.mappingReading
        if queue.isReading || !queue.unread.isEmpty {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 10) {
                    if queue.isReading {
                        ProgressView(value: Double(queue.done), total: Double(max(queue.total, 1)))
                            .controlSize(.small)
                            .frame(width: 120)
                            .accessibilityLabel("Reading sessions again")
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
                            .accessibilityHidden(true)
                    }
                    Text(Self.line(queue))
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(Self.line(queue))
                        .accessibilityIdentifier("logbook.mappingReading")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(.bar)
        }
    }

    static func line(_ queue: MappingReadingQueue) -> String {
        if queue.isReading {
            return "Reading \(min(queue.done + 1, queue.total)) of \(queue.total) sessions with the new mapping…"
        }
        let count = queue.unread.count
        return count == 1
            ? "The figures of 1 session are from before the mapping changed: its file is missing or cannot be read."
            : "The figures of \(count) sessions are from before the mapping changed: their files are missing or "
                + "cannot be read."
    }
}
