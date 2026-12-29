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
    let sample: CalculatedFieldSample
    let keep: (CalculatedFieldSpec) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var typed: CalculatedFieldSpec
    @FocusState private var focus: Field?
    @ScaledMetric(relativeTo: .callout) private var messageHeight: CGFloat = 54

    private enum Field { case name, expression, unit }

    init(
        original: CalculatedFieldSpec?, chain: ProcessingChain, level: AttributeMappingScope,
        sample: CalculatedFieldSample, keep: @escaping (CalculatedFieldSpec) -> Void
    ) {
        self.original = original
        self.chain = chain
        self.level = level
        self.sample = sample
        self.keep = keep
        _typed = State(initialValue: original ?? CalculatedFieldCheck.blank)
    }

    private var check: CalculatedFieldCheck {
        CalculatedFieldCheck(
            typed, changing: original, in: chain, has: sample.session.map { session in { session[$0] != nil } })
    }

    var body: some View {
        let check = check
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading) {
                Text(original == nil ? "New Calculated Field" : "Edit Calculated Field").font(.title2)
                Text(reach).foregroundStyle(.secondary)
            }
            Form {
                field("Name", text: $typed.name, prompt: "kph", focus: .name)
                LabeledContent("Expression") {
                    HStack {
                        textField("Expression", text: $typed.expression, prompt: "speed * 3.6", focus: .expression)
                            .font(.body.monospaced())
                        channels
                    }
                }
                field("Unit", text: $typed.unit, prompt: "Optional", focus: .unit)
            }
            .formStyle(.grouped)
            // The room is kept, so that the sheet does not change size with each character typed.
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

    /// Named by the modifier alone: the row has the word on it already (#1028).
    private func textField(_ name: String, text: Binding<String>, prompt: String, focus: Field) -> some View {
        TextField("", text: text, prompt: Text(prompt))
            .labelsHidden()
            .autocorrectionDisabled()
            .focused($focus, equals: focus)
            .accessibilityLabel(name)
            .accessibilityIdentifier("calculated.\(name.lowercased())")
    }

    /// The channels of the file on show, each written into the expression the way it has to be there.
    private var channels: some View {
        Menu("Insert Channel") {
            ForEach(sample.session?.orderedChannels.map(\.role) ?? [], id: \.identifier) { role in
                Button(role.pickerTitle) { insert(role) }
            }
        }
        .fixedSize()
        .disabled(sample.session == nil)
        .help(
            sample.session == nil
                ? "There is no file to take the channels from; type a channel’s name"
                : "Put a channel of \(sample.name) at the end of the expression"
        )
        .accessibilityIdentifier("calculated.insert")
    }

    private func insert(_ role: ChannelRole) {
        let before = typed.expression
        let needsSpace = before.last.map { !$0.isWhitespace && $0 != "(" } ?? false
        typed.expression = before + (needsSpace ? " " : "") + Expression.reference(to: role)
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
            if !check.missing.isEmpty {
                let names = check.missing.map { "“\($0)”" }.formatted(.list(type: .or))
                note(
                    "\(sample.name) has no \(names), so this field gives nothing there.",
                    identifier: "calculated.missing")
            }
            if check.nameProblem == nil, check.expressionProblem == nil, check.replaced == nil, check.missing.isEmpty {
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
