import ProjectModel
import SwiftUI

/// The levels of the Attributes window (#200, #932): the Logbook's — all sessions, a car, a session —
/// and, under the name of the video in front, those the video has of its own (#933).
struct AttributeScopeSidebar: View {
    let place: AttributeWindowPlace
    /// The session the window was opened on, when it was.
    let session: LogbookEntry?
    let editor: EditorModel?
    /// What of the video in front is mapped in the video.
    let levels: VideoMappingLevels
    @Binding var selection: AttributeMappingScope?

    var body: some View {
        List(selection: $selection) {
            Section("Applies to") {
                Label("All Sessions", systemImage: "globe")
                    .tag(AttributeMappingScope.global)
                    .help("Every session and the videos made from them; kept in Settings")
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
            if let editor, levels.hasVideoLevel || !levels.files.isEmpty {
                Section(editor.exportBaseName) {
                    if levels.hasVideoLevel {
                        Label("This Video", systemImage: "film")
                            .tag(AttributeMappingScope.project)
                            .help(
                                "Where the files of this video that do not follow the Logbook differ from all sessions"
                            )
                            .accessibilityIdentifier("attributes.scope.project")
                    }
                    ForEach(levels.files.compactMap(editor.project.input), id: \.id) { input in
                        Label(input.label, systemImage: "waveform.path.ecg")
                            .tag(AttributeMappingScope.input(input.id))
                            .help(
                                input.dataSettings?.logbookMapping == nil
                                    ? "Where this file differs from the video, when it is the exception"
                                    : "The mapping the video keeps for this file, which does not follow the Logbook's"
                            )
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

/// In place of the table while the level that was chosen is not there any more (#932): what became of it,
/// and where to go on, in the words of the view on show.
struct AttributeLevelGone: View {
    let loss: AttributeWindowPlace.Loss
    let onProcessing: Bool
    /// On to the session a file of the video follows.
    var showSession: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(loss.title(onProcessing: onProcessing), systemImage: "questionmark.square.dashed")
        } description: {
            Text(loss.explanation(onProcessing: onProcessing))
        } actions: {
            if let showSession {
                Button(onProcessing ? "Show Its Session" : "Map Its Session", action: showSession)
                    .accessibilityIdentifier("attributes.levelGone.session")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("attributes.levelGone")
    }
}

/// The import report of the session of the Logbook the window reads (#932), or why there is none.
struct AttributeSampleReport: View {
    let sample: AttributeSample
    /// The car the window is about, if it is about one.
    let car: String?
    let filter: String
    @Binding var showEverything: Bool

    var body: some View {
        if let session = sample.session {
            VStack(spacing: 0) {
                // A car's report is one of its sessions': which one has to be said.
                Text("The file of \(name)")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("attributes.report.session")
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.bar)
                Divider()
                ImportReportTable(
                    report: session.importReport, gps: session.gpsQuality, filter: filter,
                    showEverything: $showEverything)
            }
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
                    "The import report says what became of each column of a session’s file. "
                        + (car.map { "No session in the Logbook is in \($0) yet." }
                            ?? "The Logbook has no session yet.")))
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

/// The sessions being read again for a mapping, or a way of working on the data, that changed (#931, #935), at the foot of the Attributes window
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
                    Text(queue.line)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(queue.line)
                        .accessibilityIdentifier("logbook.mappingReading")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(.bar)
        }
    }
}
