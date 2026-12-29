import ProjectModel
import SwiftUI
import TelemetryKit

/// How the sessions of a car, or one session, are worked on as their files are read, and the calculated fields
/// of every level (#935): the Processing view of the Attributes window. What each setting is and where that
/// comes from is said as a row of the mapping's table says it.
struct ProcessingView: View {
    let chain: ProcessingChain
    let level: AttributeMappingScope
    /// Whether the window is about a car or a session, which the settings are for.
    let hasSubject: Bool
    /// Who follows what is set here.
    let explanation: String
    /// The file on show, for the channels an expression can read; `nil` while there is none.
    let file: CalculatedFieldFile?
    /// The field in the sheet. The window's, which goes nowhere else while there is one.
    @Binding var editing: CalculatedFieldEdit?
    let write: (DataProcessing) -> Void

    @ScaledMetric(relativeTo: .body) private var rowInset: CGFloat = 4

    var body: some View {
        Form {
            if chain.hasSettings { settings } else { noSettings }
            calculatedFields
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                footer
            }
            .background(.bar)
        }
        // Not with a field in the sheet already, which a new one would take the place of.
        .focusedSceneValue(\.addCalculatedField, editing == nil ? AddCalculatedFieldAction(perform: add) : nil)
        .sheet(item: $editing) { edit in
            CalculatedFieldSheet(original: edit.original, chain: chain, level: level, file: file) { field in
                write(chain.own.keeping(field, for: edit.original))
            }
        }
    }

    // MARK: - The settings

    private var settings: some View {
        Section {
            ForEach(ProcessingSetting.allCases) { setting in
                HStack {
                    VStack(alignment: .leading) {
                        Text(setting.title)
                        Text(chain.summary(of: setting)).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("processing.\(setting.rawValue).summary")
                    Spacer()
                    picker(setting)
                }
                .help(setting.explanation)
            }
        } header: {
            Text("Processing")
        } footer: {
            Text(
                "Lap, sector and run times never move with these settings: they are taken from the positions as "
                    + "they were recorded. Speeds, corners, grip and performance runs follow them."
            )
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("processing.times")
        }
    }

    /// *Automatic* names what the levels above come to, which is what choosing it goes back to.
    private func picker(_ setting: ProcessingSetting) -> some View {
        let own = setting.value(in: chain.own)
        return Picker(
            setting.title,
            selection: Binding(get: { own }, set: { write(setting.setting($0, in: chain.own)) })
        ) {
            Text("Automatic (\(setting.name(of: chain.automatic(setting))))").tag(Double?.none)
            Divider()
            ForEach(setting.choices(with: own), id: \.self) { Text(setting.name(of: $0)).tag(Double?.some($0)) }
        }
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("processing.\(setting.rawValue)")
    }

    private var noSettings: some View {
        Section("Processing") {
            Text(
                "Speed and heading from GPS, resampling and smoothing are set for a car or for one session. "
                    + (hasSubject
                        ? "Choose which in the sidebar."
                        : "To set them, choose a session in the Logbook and open this window from it.")
            )
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("processing.noSettings")
        }
    }

    // MARK: - Calculated fields

    private var calculatedFields: some View {
        let fields = chain.fields
        let readings = chain.readings(in: file)
        return Section("Calculated Fields") {
            if fields.isEmpty {
                Text(
                    "None yet. A calculated field is a channel of your own, worked out from the others: the "
                        + "average of two tyre temperatures, or a speed in another unit."
                )
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("processing.fields.empty")
            }
            // By place as well as name: a level can hold two of one name, though none is made here.
            ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                row(field, readings[field.spec.name] ?? CalculatedFieldReading())
            }
            Button("Add Calculated Field…", action: add)
                .help("Work a channel out from the others")
                .accessibilityIdentifier("processing.fields.add")
        }
    }

    private func row(_ field: ProcessingChain.Field, _ reading: CalculatedFieldReading) -> some View {
        let spec = field.spec
        let isOwn = field.origin == .here
        return HStack {
            VStack(alignment: .leading) {
                Text(spec.name)
                Text(spec.formula).font(.callout.monospaced()).foregroundStyle(.secondary)
                if let fault = ExpressionFault.of(spec.expression) { warning(fault.message) }
                // As the sheet says it, from the same reading.
                ForEach(reading.notes, id: \.self) { warning($0) }
                if !isOwn { Text(field.origin.phrase).font(.caption).foregroundStyle(.secondary) }
                if let replaced = field.replaced {
                    Text(replaced.sentence).font(.caption).foregroundStyle(.secondary)
                }
                if reading.replacesColumn {
                    Text(CalculatedFieldReading.replacingColumn).font(.caption).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("processing.field.\(spec.name)")
            Spacer()
            if isOwn {
                Button("Edit…") { editing = CalculatedFieldEdit(original: spec) }
                    .accessibilityLabel("Edit \(spec.name)")
                    .accessibilityIdentifier("processing.field.\(spec.name).edit")
                Button(role: .destructive) {
                    write(chain.own.removing(spec))
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help(field.replaced == nil ? "Remove this field" : "Remove this field, and use the one it replaces")
                .accessibilityLabel("Remove \(spec.name)")
                .accessibilityIdentifier("processing.field.\(spec.name).remove")
            }
        }
        .help(
            isOwn
                ? spec.formula
                : "Set at a wider level. Change it there, or add a field with this name to replace it here.")
    }

    private func warning(_ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
                .accessibilityHidden(true)
        }
        .font(.caption)
    }

    private func add() {
        if editing == nil { editing = CalculatedFieldEdit(original: nil) }
    }

    // MARK: - The foot

    private var footer: some View {
        HStack {
            Text(explanation).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("processing.explanation")
            HelpLink { HelpLinks.openGuide(at: .processing) }
                .help("What these settings do, and how to write a calculated field, in the user guide")
                .accessibilityIdentifier("processing.help")
        }
        .padding(.horizontal)
        .padding(.vertical, rowInset * 2)
    }
}

/// In place of the Processing view at a video's own levels: whose settings a data file has is chosen in its inspector.
struct ProcessingIsVideos: View {
    var body: some View {
        ContentUnavailableView(
            "Chosen in the Video", systemImage: "film",
            description: Text(
                "Select the data file in the video: under Processing, its inspector says whether it is worked on as in "
                    + "the Logbook or in the video’s own way. For the Logbook, choose All Sessions, a car or a "
                    + "session in the sidebar.")
        )
        .accessibilityIdentifier("processing.video")
    }
}

/// A field being changed, or a new one, in its sheet.
struct CalculatedFieldEdit: Identifiable {
    let id = UUID()
    let original: CalculatedFieldSpec?
}

struct AttributeTabHold {}

/// Opens the sheet of a new field, for Edit ▸ Add Calculated Field….
struct AddCalculatedFieldAction {
    let perform: () -> Void
    func callAsFunction() { perform() }
}

extension FocusedValues {
    /// Adds a calculated field at the level the Attributes window shows, while that is its Processing view.
    @Entry var addCalculatedField: AddCalculatedFieldAction?
    /// There while the Attributes window has a field in its sheet, and so stays on the view it shows.
    @Entry var attributeTabHold: AttributeTabHold?
}
