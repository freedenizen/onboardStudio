import ProjectModel
import SwiftUI

/// Whose the data files just added are (#841), asked on the project's window. A second logger's
/// file — an ECU's or a CAN logger's beside the GPS logger's — is the same drive and belongs to
/// this session; another car's, or another run's, is a session of its own. The app proposes an
/// answer from the files' clocks, which a second logger often has wrong, and the user decides.
struct WhoseFileSheet: View {
    let editor: EditorModel
    @State var request: WhoseFileRequest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(request.rows.count == 1 ? "Whose Is This Data File?" : "Whose Are These Data Files?")
                    .font(.headline)
                Text(explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach($request.rows) { $row in
                        WhoseFileRowView(row: $row, thisSession: request.thisSession, knownCars: request.knownCars)
                        if row.id != request.rows.last?.id { Divider() }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    editor.whoseFileRequest = nil
                    editor.statusMessage = "Added no data files."
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .help("Add none of these files to the project")
                .accessibilityIdentifier("whoseFile.cancel")
                Button(addTitle) {
                    editor.addAnswered(request)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!request.isComplete || request.adding == 0)
                .help(addHelp)
                .accessibilityIdentifier("whoseFile.add")
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var explanation: String {
        let it = request.rows.count == 1 ? "This file is" : "These files are"
        return "\(it) not in the logbook yet. A second logger of the same drive — an ECU's or a CAN logger's — "
            + "belongs to its session and is not counted as a session of its own."
    }

    /// "Add", or "Add 2 Files" when some of several are added. With every file left out there is
    /// nothing to add: the button is dimmed, and Cancel is the way out.
    private var addTitle: String {
        request.adding == request.rows.count || request.adding == 0
            ? (request.rows.count == 1 ? "Add" : "Add \(request.rows.count) Files")
            : "Add \(request.adding) File\(request.adding == 1 ? "" : "s")"
    }

    private var addHelp: String {
        if request.adding == 0 { return "Every file is set to Don’t Add: Cancel adds none" }
        if !request.isComplete { return "Choose the session each file belongs to first" }
        return "Add the files to the project and file them in the logbook as answered"
    }
}

/// One file: its name, when it ran, whose it is, and what that answer needs.
private struct WhoseFileRowView: View {
    @Binding var row: WhoseFileRow
    let thisSession: String?
    let knownCars: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "doc.text").foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).fontWeight(.semibold)
                        .accessibilityIdentifier("whoseFile.name.\(row.name)")
                    Text(row.clockNote).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Belongs to").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Picker("Whose \(row.name) Is", selection: $row.answer) {
                        if let thisSession {
                            Text("This Session").tag(WhoseFile.thisSession)
                                .help("Another logger of \(thisSession)")
                        }
                        Text("New Session").tag(WhoseFile.newSession)
                        Text("Another Session in the Logbook").tag(WhoseFile.anotherSession)
                            .disabled(row.sameDay.isEmpty && row.otherSessions.isEmpty)
                        Divider()
                        Text("Don’t Add").tag(WhoseFile.dontAdd)
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help(answerHelp)
                    .accessibilityIdentifier("whoseFile.answer.\(row.name)")
                }
                switch row.answer {
                case .thisSession:
                    if let thisSession {
                        GridRow {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            Text("Kept with \(thisSession), as another logger of it.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                case .newSession:
                    GridRow {
                        Text("Car").foregroundStyle(.secondary)
                        carField
                    }
                case .anotherSession:
                    GridRow {
                        Text("Session").foregroundStyle(.secondary)
                        sessionPicker
                    }
                case .dontAdd:
                    EmptyView()
                }
            }
        }
    }

    private var answerHelp: String {
        let proposed: String =
            switch row.proposal {
            case .thisSession: "This Session was proposed: the file ran while this session's did."
            default: "New Session was proposed: the file did not run while this session's did."
            }
        return proposed + " A second logger's clock is often wrong; choose what it is."
    }

    /// The car the new session is filed under: shown, so a session of another car is not filed
    /// under this one's unseen, and changeable.
    private var carField: some View {
        HStack(spacing: 4) {
            TextField("Car", text: $row.car, prompt: Text("No car"))
                .labelsHidden()
                .frame(maxWidth: 220)
                .accessibilityLabel("Car of \(row.name)")
                .accessibilityIdentifier("whoseFile.car.\(row.name)")
            if !knownCars.isEmpty {
                Menu {
                    ForEach(knownCars, id: \.self) { known in
                        Button(known) { row.car = known }
                    }
                } label: {
                    Label("Cars in the Logbook", systemImage: "car")
                }
                .labelStyle(.iconOnly).fixedSize()
                .help("A car the logbook already knows")
                .accessibilityIdentifier("whoseFile.car.known.\(row.name)")
            }
        }
        .help("The car the new session is filed under in the logbook")
    }

    /// The Logbook's sessions, that day's first, nearest in time first.
    private var sessionPicker: some View {
        Picker("Session of \(row.name)", selection: $row.session) {
            if row.session == nil { Text("Choose a Session").tag(UUID?.none) }
            if !row.sameDay.isEmpty {
                Section("The Same Day") {
                    ForEach(row.sameDay) { entry in
                        Text(EditorModel.sessionTitle(entry)).tag(UUID?.some(entry.id))
                    }
                }
            }
            if !row.otherSessions.isEmpty {
                Section(row.sameDay.isEmpty ? "Sessions" : "Other Days") {
                    ForEach(row.otherSessions) { entry in
                        Text(EditorModel.sessionTitle(entry)).tag(UUID?.some(entry.id))
                    }
                }
            }
        }
        .labelsHidden()
        .frame(maxWidth: 380, alignment: .leading)
        .help("The logbook session this file is another logger of")
        .accessibilityIdentifier("whoseFile.session.\(row.name)")
    }
}
