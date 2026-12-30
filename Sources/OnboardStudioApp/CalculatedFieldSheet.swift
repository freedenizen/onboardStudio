import ProjectModel
import SwiftUI
import TelemetryKit

/// One calculated field of a level of the Logbook, new or being changed (#935). A sheet, so that a field is one
/// step of Undo and none is kept half typed: the sessions it reaches are read again when it is.
struct CalculatedFieldSheet: View {
    /// `nil` for a new one.
    let original: CalculatedFieldSpec?
    let chain: ProcessingChain
    let level: AttributeMappingScope
    /// The file on show; `nil` while there is none, or it is still being read.
    let file: CalculatedFieldFile?
    let keep: (CalculatedFieldSpec) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var typed: CalculatedFieldSpec
    @FocusState private var focus: Field?
    @ScaledMetric(relativeTo: .callout) private var messageHeight: CGFloat = 68

    private enum Field { case name, expression, unit }

    init(
        original: CalculatedFieldSpec?, chain: ProcessingChain, level: AttributeMappingScope,
        file: CalculatedFieldFile?, keep: @escaping (CalculatedFieldSpec) -> Void
    ) {
        self.original = original
        self.chain = chain
        self.level = level
        self.file = file
        self.keep = keep
        _typed = State(initialValue: original ?? CalculatedFieldCheck.blank)
    }

    private var check: CalculatedFieldCheck { CalculatedFieldCheck(typed, changing: original, in: chain, file: file) }

    var body: some View {
        let check = check
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading) {
                Text(original == nil ? "New Calculated Field" : "Edit Calculated Field").font(.title2)
                Text(reach).foregroundStyle(.secondary)
            }
            Form {
                field("Name", text: $typed.name, prompt: "kph", focus: .name)
                expression
                field("Unit", text: $typed.unit, prompt: "Optional", focus: .unit)
            }
            .formStyle(.grouped)
            // The room of two notes of two lines is kept, so that the sheet does not change size as one is typed.
            messages(check)
                .frame(maxWidth: .infinity, minHeight: messageHeight, alignment: .topLeading)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("calculated.cancel")
                Button(original == nil ? "Add" : "Save") {
                    keep(check.field)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!check.isComplete)
                .accessibilityIdentifier("calculated.keep")
            }
        }
        .padding(20)
        .frame(width: 560)
        .defaultFocus($focus, .name)
    }

    private var reach: String {
        switch level {
        case .session: "For this session"
        case .car: "For every session in this car"
        case .global, .project, .input: "For all sessions"
        }
    }

    // MARK: - The fields

    private func field(_ name: String, text: Binding<String>, prompt: String, focus: Field) -> some View {
        LabeledContent(name) { textField(name, text: text, prompt: prompt, focus: focus) }
    }

    /// The field across the whole row, under its name and the menu: beside them it was the narrowest there is, and the
    /// row broke in two once the expression was longer than it, as it was typed (#1041).
    private var expression: some View {
        VStack(alignment: .leading) {
            HStack {
                // The field has the name; read out beside it, it would be said twice.
                Text("Expression").accessibilityHidden(true)
                Spacer()
                channels
            }
            textField("Expression", text: $typed.expression, prompt: "speed * 3.6", focus: .expression)
                .font(.body.monospaced())
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
        }
    }

    /// Named by the modifier alone: the row has the word on it already (#1028).
    private func textField(_ name: String, text: Binding<String>, prompt: String, focus: Field) -> some View {
        TextField("", text: text, prompt: Text(prompt))
            .fieldUndo()
            .labelsHidden()
            .autocorrectionDisabled()
            .focused($focus, equals: focus)
            .accessibilityLabel(name)
            .accessibilityIdentifier("calculated.\(name.lowercased())")
    }

    /// The channels there are to read, each written into the expression the way it has to be there. Those whose
    /// names cannot be written are listed too, dimmed and with why: they are in the file, and looked for.
    private var channels: some View {
        let listed = ReadableChannel.list(in: file, chain: chain, typing: original?.name)
        let unwritable = listed.filter { $0.reference == nil }
        return Menu("Insert Channel") {
            ForEach(listed.filter { $0.reference != nil }) { channel in
                Button(channel.role.pickerTitle) { insert(channel) }
            }
            if !unwritable.isEmpty {
                Section("With “]” in the Name: Map to an Attribute First") {
                    ForEach(unwritable) { channel in Button(channel.role.pickerTitle) {}.disabled(true) }
                }
            }
        }
        .fixedSize()
        .disabled(listed.isEmpty)
        .help(
            file.map { "Put a channel of \($0.name) at the end of the expression" }
                ?? "There is no file to take the channels from; type a channel’s name"
        )
        .accessibilityIdentifier("calculated.insert")
    }

    private func insert(_ channel: ReadableChannel) {
        guard let reference = channel.reference else { return }
        let before = typed.expression
        let needsSpace = before.last.map { !$0.isWhitespace && $0 != "(" } ?? false
        typed.expression = before + (needsSpace ? " " : "") + reference
        focus = .expression
    }

    // MARK: - What there is to say of it

    @ViewBuilder
    private func messages(_ check: CalculatedFieldCheck) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem = check.nameProblem { problemLine(problem, identifier: "calculated.nameProblem") }
            if let problem = check.expressionProblem { problemLine(problem, identifier: "calculated.problem") }
            if let replaced = check.replaced {
                note("\(replaced.sentence).", identifier: "calculated.replaces")
            }
            if check.reading.replacesColumn {
                note("\(CalculatedFieldReading.replacingColumn).", identifier: "calculated.replacesColumn")
            }
            // One element, as its text is one thing to say: the field has no value here.
            if !check.reading.notes.isEmpty {
                note(check.reading.notes.joined(separator: " "), identifier: "calculated.missing")
            }
            if hasNothingToSay(check) {
                Text(
                    "Write + - * / %, comparisons, && || and !, and the functions abs, sqrt, floor, ceil, round, "
                        + "min, max, pow, clamp and if(condition, then, otherwise). Speed is in metres a second."
                )
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
    }

    private func hasNothingToSay(_ check: CalculatedFieldCheck) -> Bool {
        check.nameProblem == nil && check.expressionProblem == nil && check.replaced == nil
            && check.reading == CalculatedFieldReading()
    }

    private func problemLine(_ text: String, identifier: String) -> some View {
        line(text, identifier: identifier) {
            Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
        }
    }

    private func note(_ text: String, identifier: String) -> some View {
        line(text, identifier: identifier) { Image(systemName: "info.circle").foregroundStyle(.secondary) }
    }

    private func line(_ text: String, identifier: String, @ViewBuilder icon: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            icon().accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier(identifier)
        }
    }
}
