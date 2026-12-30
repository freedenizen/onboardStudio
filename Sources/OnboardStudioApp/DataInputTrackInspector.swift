import ProjectModel
import SwiftUI
import TelemetryKit

/// Which circuit the file was recorded at, naming its corners, and passing the definition on.
///
/// Its own file so `DataInputInspector` stays inside SwiftLint's type-body and file-length limits:
/// sectors, circuits and track sharing each arrived from a separate branch and together took the
/// struct over both.
extension DataInputInspector {
    /// Which circuit this file was recorded at, and what the app remembers about it.
    ///
    /// The match is only ever shown, never insisted on: the driver can correct it or clear it,
    /// and nothing is applied to a project that is merely opened.
    @ViewBuilder var trackSection: some View {
        if let session = lapsSession {
            Section("Track") { logbookTrack(session) }
            Section("Corners") { logbookCorners }
        } else {
            ownTrackSection
            cornerSection
        }
    }

    @ViewBuilder private var ownTrackSection: some View {
        Section("Track") {
            if let match = editor.circuit(for: input.id) {
                LabeledContent("Circuit") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(match.circuit.displayName)
                        Text(confidence(match)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                configurationRow
                if !match.isConfident {
                    Text("Another circuit is about as close, so this is a guess. Correct it below if it is wrong.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button {
                    editor.saveTrackDefinition(for: input.id)
                } label: {
                    // A button cuts its title to one line, and the inspector opens too narrow for this one (#1026).
                    Text("Save Start/Finish, Sectors and Corner Names for This Track").lineLimit(nil)
                }
                .accessibilityIdentifier("data.saveTrack")
                savedSettingsRow
                CircuitEdgesOfferView(editor: editor, input: input.id)
                Button("Not This Circuit") { setCircuit(nil) }
            } else {
                Text("No circuit recognised. The bundled list holds 1,290 venues; search for yours.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField("Search circuits", text: $circuitSearch)
                .fieldUndo()
            ForEach(CircuitCatalog.search(circuitSearch, limit: 6)) { circuit in
                Button(circuit.displayName) {
                    setCircuit(circuit.id)
                    circuitSearch = ""
                }
            }
            sharingRow
        }
    }

    /// What is kept for the circuit, and whose it is: the driver's own, whose line and sectors can go, or one that ships
    /// with the app (#584), which the driver's own replaces.
    @ViewBuilder var savedSettingsRow: some View {
        if let key = editor.trackKey(for: input.id) {
            switch editor.trackLibrary.source(of: key) {
            case .yours:
                if editor.circuitRights(of: input.id).canReset, let question = editor.circuitReset(for: input.id) {
                    Button(question.name) { editor.resetTrackDefinition(for: input.id) }
                        .accessibilityIdentifier("data.resetTrack")
                }
                caption(
                    "You have settings of your own for this circuit. Its sessions in the Logbook, the videos that "
                        + "follow them and files added here go by them.")
            case .builtIn:
                let credit = editor.trackLibrary.definition(id: key)?.credit.map { " (\($0))" } ?? ""
                caption(
                    "Onboard Studio comes with settings for this circuit\(credit): a file added here starts with "
                        + "them. Saving your own takes their place.")
            case nil:
                EmptyView()
            }
        }
    }

    /// Which of the circuit's configurations the file drove (#549), with the ones already named.
    @ViewBuilder var configurationRow: some View {
        let known = editor.knownConfigurations(for: input.id)
        LabeledContent("Configuration") {
            HStack(spacing: 4) {
                // The hint is the prompt: as the title, a form sets it beside the field as a second label (#1026).
                CommittingTextField(
                    "",
                    text: Binding(
                        get: { editor.configuration(for: input.id) ?? "" },
                        set: { editor.setConfiguration($0, for: input.id) }),
                    prompt: Text("The usual layout")
                )
                .labelsHidden()
                .accessibilityLabel("Configuration")
                .accessibilityIdentifier("data.configuration")
                if !known.isEmpty {
                    Menu {
                        ForEach(known, id: \.self) { name in
                            Button(name) { editor.setConfiguration(name, for: input.id) }
                        }
                        if editor.configuration(for: input.id) != nil {
                            Divider()
                            Button("The Usual Layout") { editor.setConfiguration("", for: input.id) }
                        }
                    } label: {
                        Label(
                            "Configurations at This Circuit",
                            systemImage: SessionConfigurationField.symbol)
                    }
                    .labelStyle(.iconOnly).fixedSize()
                    .help("A configuration already named at this circuit")
                }
            }
        }
        .help(
            "Which layout of the circuit this file drove, such as Club Course. "
                + "Each keeps its own start/finish, sectors and turn names."
        )
    }

    /// Handing a track definition to another driver, and taking one.
    ///
    /// The point of a file rather than a private library: no licence anywhere covers sector
    /// geometry or corner numbering, so what one driver works out is the only source there is.
    @ViewBuilder var sharingRow: some View {
        exportTrackButton
        if editor.circuitRights(of: input.id).importing != nil {
            Button("Import Track Definition…") { editor.importTrackDefinition(for: input.id) }
                .accessibilityIdentifier("data.importTrack")
        }
        Text("The start/finish line, the sectors and the corner names, in one file to pass on.")
            .font(.caption).foregroundStyle(.secondary)
    }

    var exportTrackButton: some View {
        Button("Export Track Definition…") { editor.exportTrackDefinition(for: input.id) }
            .accessibilityIdentifier("data.exportTrack")
            .disabled(editor.trackDefinition(for: input.id) == nil)
    }

    /// Names for the corners the detector found, in driving order.
    ///
    /// Circuits number their own corners and rarely do it 1…N — Sonoma runs 3, 3a, 4, 4a — and no
    /// source publishes the numbering, so the driver supplies it once and the track definition
    /// keeps it. Names attach to the corners *found*, which are the ones numbered on the map, so
    /// it does not matter that a curvature detector and a circuit's official count disagree.
    @ViewBuilder var cornerSection: some View {
        Section("Corners") {
            CircuitTurnsOffer(editor: editor, input: input.id)
            let corners = editor.corners(for: input.id)
            let names = editor.cornerNames(for: input.id)
            if corners.isEmpty {
                Text("Naming corners needs laps and a GPS trace to find them in.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let setByHand = editor.turnsSetByHand(for: input.id)
                DisclosureGroup("\(corners.count) \(setByHand ? "set" : "found")", isExpanded: $showCorners) {
                    ForEach(Array(corners.enumerated()), id: \.offset) { index, corner in
                        LabeledContent("Corner \(index + 1)") {
                            HStack {
                                Text(corner.turnsRight ? "right" : "left").foregroundStyle(.secondary)
                                // The hint is the prompt: as the title, a form sets it beside the field
                                // as a second label (#1028).
                                CommittingTextField(
                                    "",
                                    text: Binding(
                                        get: { label(at: index, in: names) },
                                        set: { editor.setCornerLabel($0, at: index, for: input.id) }),
                                    prompt: Text(index < names.count ? names[index].label : "\(index + 1)")
                                )
                                .labelsHidden()
                                .frame(width: cornerNameWidth)
                                .accessibilityLabel("Corner \(index + 1) name")
                            }
                        }
                    }
                }
                Text(
                    "Until they are named the map counts these 1…\(corners.count), which is not what the circuit "
                        + "calls them. Type the real names — 3a and the like. Each name stays on its turn, "
                        + "and a corner left blank among named ones is not numbered on the map."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The name typed for a corner, blank when it is only counted or called by its neighbours —
    /// which the field's placeholder then shows.
    func label(at index: Int, in names: [CornerName]) -> String {
        guard index < names.count, names[index].source == .named else { return "" }
        return names[index].label
    }

    func confidence(_ match: CircuitCatalog.Match) -> String {
        let unit = LogbookWindow.distanceUnit
        let distance = String(
            format: "%.2f %@ from the session centre", unit.value(meters: match.distanceKm * 1000), unit.symbol)
        let runnerUp = match.runnerUpKm.map { ", next \(unit.text(meters: $0 * 1000))" } ?? ""
        return distance + runnerUp + (match.nameAgrees ? ", and the file agrees" : "")
    }

    func setCircuit(_ id: String?) {
        guard editor.circuitRights(of: input.id).canSetHere else { return }
        let recognised = editor.circuit(for: input.id)?.circuit.id
        update(id == nil ? "Clear Circuit" : "Set Circuit") {
            // The edges are that place's and no other's.
            $0.setCircuit(
                id, recognised: recognised, definition: editor.circuitDefinition(id, configuration: $0.configuration))
        }
    }

}
