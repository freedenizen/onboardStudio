import ProjectModel
import SwiftUI
import TelemetryKit

/// How a data file is worked on, in its inspector (#935): as its session is in the Logbook, where it is then changed,
/// or as this video says.
extension DataInputInspector {
    private var source: ProcessingSource { editor.processingSource(settings) }

    @ViewBuilder var processingSection: some View {
        let choices = editor.processingChoices(of: input)
        Section("Processing") {
            if !choices.isEmpty {
                Picker(
                    "Settings",
                    selection: Binding(get: { source }, set: { editor.chooseProcessing($0, for: input.id) })
                ) {
                    ForEach(choices, id: \.self) { Text($0.title).tag($0) }
                }
                // The word beside a form's pop-up is linked to it and is no label of its own, which is what some tools
                // read. The label is on show, so this is not said twice as beside a hidden one (#1028).
                .accessibilityLabel("Settings")
                .help(ProcessingWording.help)
                .accessibilityIdentifier("data.processingSource")
                caption(sourceWords).accessibilityIdentifier("data.processingSource.words")
            }
            if source == .own {
                processingControls
            } else {
                ForEach(ProcessingSetting.allCases) { setting in
                    logbookRow(setting.title, setting.name(of: setting.value(in: settings.processing) ?? setting.usual))
                        .help(setting.explanation)
                        .accessibilityIdentifier("data.processing.\(setting.rawValue)")
                }
                editInLogbook("Settings", identifier: "data.processing.edit")
            }
        }
    }

    /// While the cars cannot be read, what is set for them is not known.
    private var sourceWords: String {
        source == .logbook && editor.processingInForce(for: input) == nil
            ? ProcessingWording.unreadable : ProcessingWording.explanation(source, settings)
    }

    /// For a file that has its settings from there now: a copy that is kept is no longer the Logbook's to change.
    /// `what` is said beside the title, which both sections have, to who hears them without the section.
    @ViewBuilder private func editInLogbook(_ what: String, identifier: String) -> some View {
        if source == .logbook, let entry = settings.logbookEntryID.flatMap(editor.logbookEntry) {
            OpenAttributeWindowButton(
                "Edit in the Logbook…", identifier: identifier, tab: .processing, entry: entry
            )
            .accessibilityLabel("Edit in the Logbook: \(what)")
            .help("Open the Processing view of this session, where it is set for the session, its car or all sessions")
        }
    }

    @ViewBuilder private var processingControls: some View {
        Toggle(
            "Derive speed from GPS when missing",
            isOn: processingField(\.deriveSpeedFromPosition, name: "Toggle Speed Derivation"))
        Toggle(
            "Derive heading from GPS when missing",
            isOn: processingField(\.deriveHeadingFromPosition, name: "Toggle Heading Derivation"))
        Picker(
            "Resample",
            selection: Binding(
                get: { settings.resampleHertz ?? 0 },
                set: { v in updateProcessing("Change Resampling") { $0.resampleHertz = v > 0 ? v : nil } })
        ) {
            // With the one it has, which the Logbook can have said, or it would show none.
            ForEach(ProcessingSetting.resampling.choices(with: settings.resampleHertz), id: \.self) {
                Text(ProcessingSetting.resampling.name(of: $0)).tag($0)
            }
        }
        .accessibilityLabel("Resample")
        .accessibilityIdentifier("data.resample")
        SliderField(
            "Smoothing", value: processingField(\.smoothingSeconds, name: "Change Smoothing"), in: 0...3, step: 0.1,
            scale: .plain(fractionDigits: 1), unit: "s"
        )
        .help("How long a change takes to show, in seconds; 0 turns smoothing off")
    }

    @ViewBuilder var calculatedFieldsSection: some View {
        Section("Calculated Fields") {
            if source == .own { calculatedFieldControls } else { calculatedFieldsToRead }
        }
    }

    @ViewBuilder private var calculatedFieldsToRead: some View {
        if settings.calculatedFields.isEmpty {
            Text(source == .logbook ? "The Logbook has none for this session." : "None.").foregroundStyle(.secondary)
                .accessibilityIdentifier("data.fields.none")
        }
        ForEach(Array(settings.calculatedFields.enumerated()), id: \.offset) { _, spec in
            VStack(alignment: .leading, spacing: 4) {
                Text(spec.name)
                Text(spec.formula).font(.callout.monospaced()).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("data.field.\(spec.name)")
        }
        editInLogbook("Calculated Fields", identifier: "data.fields.edit")
    }

    @ViewBuilder private var calculatedFieldControls: some View {
        ForEach(Array(settings.calculatedFields.enumerated()), id: \.offset) { index, spec in
            CalculatedFieldRow(spec: spec, valid: (try? Expression(spec.expression)) != nil) { newSpec in
                updateProcessing("Edit Calculated Field") {
                    // What was typed for a field taken away meanwhile is not another's.
                    guard $0.calculatedFields.indices.contains(index), $0.calculatedFields[index] == spec else {
                        return
                    }
                    $0.calculatedFields[index] = newSpec
                }
            } remove: {
                updateProcessing("Remove Calculated Field") {
                    guard $0.calculatedFields.indices.contains(index) else { return }
                    $0.calculatedFields.remove(at: index)
                }
            }
        }
        Button("Add Calculated Field") {
            updateProcessing("Add Calculated Field") {
                $0.calculatedFields.append(
                    CalculatedFieldSpec(
                        name: "field\($0.calculatedFields.count + 1)", expression: "speed * 3.6", unit: "km/h"))
            }
        }
        Text(
            "Channels by identifier (speed, rpm, obd:Coolant, [aux:Oil temp]); + − × ÷, comparisons, "
                + "if(cond, a, b), min, max, abs, clamp."
        )
        .font(.caption).foregroundStyle(.secondary)
    }

    private func processingField<T>(_ keyPath: WritableKeyPath<DataInputSettings, T>, name: String) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { value in updateProcessing(name) { $0[keyPath: keyPath] = value } })
    }

    /// For what is the video's own only while the file does not follow the Logbook: a field of the controls that go
    /// when it does writes what was typed after that, and it would be lost with the next change there.
    private func updateProcessing(_ name: String, _ change: (inout DataInputSettings) -> Void) {
        update(name) {
            guard !$0.followsLogbookProcessing else { return }
            change(&$0)
        }
    }
}
