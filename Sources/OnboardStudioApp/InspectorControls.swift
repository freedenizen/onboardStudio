import ProjectModel
import SwiftUI

/// Small controls shared by the inspector panels.

/// A number field that writes to the project once: on Return, when focus leaves it, or one step
/// per press of ↑/↓ (#205, #208).
///
/// `TextField(value:format:)` on its own updates its binding as the digits are typed, so typing
/// 200 was three undo steps — 2, 20, 200 — and three recompiles. This edits a draft instead, like
/// `CommittingTextField`, and Escape abandons it.
struct NumberField: View {
    let title: String
    @Binding var value: Double
    let fractionDigits: ClosedRange<Int>
    let step: Double
    let range: ClosedRange<Double>?
    let grouped: Bool
    let followsTyping: Bool

    @State private var draft: Double
    @State private var pending = false
    /// How many times it took a value nobody typed in it, for `fieldUndo`.
    @State private var taken = 0
    @State private var id = UUID()
    @FocusState private var focused: Bool
    /// Told when something is typed, in a sheet whose Done has to take it first.
    @Environment(FieldTyping.self) private var typing: FieldTyping?

    /// `step` is how far one press of ↑/↓ moves the value. It defaults to 1, which suits the
    /// percentages, degrees and counts most of these fields hold — pass a smaller step for a
    /// field that lives between 0 and 1, where ±1 would be useless. `grouped` is whether
    /// thousands are set apart, which a count wants and a time in seconds does not.
    ///
    /// `followsTyping` writes the value with every digit in place of on Return or leaving the field: only for one
    /// that is no edit until the sheet it is in is done, where what it changes is to be seen as it is typed.
    init(
        _ title: String, value: Binding<Double>, fractionDigits: ClosedRange<Int> = 0...3,
        step: Double = 1, range: ClosedRange<Double>? = nil, grouped: Bool = true,
        followsTyping: Bool = false
    ) {
        self.title = title
        _value = value
        _draft = State(initialValue: value.wrappedValue)
        self.fractionDigits = fractionDigits
        self.step = step
        self.range = range
        self.grouped = grouped
        self.followsTyping = followsTyping
    }

    var body: some View {
        TextField(
            title, value: $draft,
            format: .number.precision(.fractionLength(fractionDigits)).grouping(grouped ? .automatic : .never)
        )
        .focused($focused)
        .onSubmit(commit)
        .onChange(of: draft) { _, new in
            guard focused else { return }
            // Not once it is taken back, with ⌘Z or by hand: an edit made elsewhere after that is not to be undone by
            // leaving the field (#1052).
            pending = TypedNumber.isTyped(new, over: value, fractionDigits: fractionDigits.upperBound)
            if pending, followsTyping { commit() }
        }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onChange(of: value) { _, new in if !pending { take(new) } }
        .fieldUndo(taken: taken)
        .onChange(of: pending) { _, isPending in typing?.set(id, isTyping: isPending) }
        .onDisappear {
            commit()
            typing?.set(id, isTyping: false)
        }
        // Bare ↑/↓ only. Inside a text field ⇧↑/⇧↓ extend the selection, which is the standard
        // macOS gesture and belongs to the field editor; `onKeyPress(keys:)` does not match a
        // modified key anyway, so they are left alone on purpose rather than by accident.
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            adjust(by: press.key == .upArrow ? step : -step)
            return .handled
        }
        .onKeyPress(.escape) {
            guard pending else { return .ignored }
            draft = value
            pending = false
            focused = false
            return .handled
        }
    }

    private func commit() {
        guard pending else { return }
        pending = false
        let clamped = range.map { min(max(draft, $0.lowerBound), $0.upperBound) } ?? draft
        take(clamped)
        value = clamped
    }

    /// Each press is its own edit, from whatever the field shows — typed or not.
    private func adjust(by amount: Double) {
        let moved = (pending ? draft : value) + amount
        let clamped = range.map { min(max(moved, $0.lowerBound), $0.upperBound) } ?? moved
        pending = false
        take(clamped)
        value = clamped
    }

    /// Shows a value nobody typed.
    private func take(_ new: Double) {
        guard new != draft else { return }
        draft = new
        taken += 1
    }
}

/// A slider with a box beside it for the exact value (#266): a slider is quick but imprecise, and
/// the box takes what the user has in mind — 12 %, 3.5 s, −90° — in the units they think in
/// (`ValueScale`), held to the slider's range.
///
/// The row reads name, slider, box, unit, like the Format inspector in Keynote and Pages. Dragging
/// is one undo step (#243); typing is one more, on Return or leaving the box, and ↑/↓ in the box
/// step it as the slider does. `identifier` names the slider for UI tests; the box is
/// `identifier.value`.
struct SliderField: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double?
    let scale: ValueScale
    let unit: String
    let minimumLabel: String?
    let maximumLabel: String?
    let identifier: String?
    @Environment(\.undoManager) private var undoManager
    @State private var drag = SliderDrag()

    init(
        _ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double? = nil,
        scale: ValueScale = .plain(), unit: String = "", minimumLabel: String? = nil,
        maximumLabel: String? = nil, identifier: String? = nil
    ) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.scale = scale
        self.unit = unit
        self.minimumLabel = minimumLabel
        self.maximumLabel = maximumLabel
        self.identifier = identifier
    }

    /// Wide enough for "−180" or "100.0" at the system size; the content fixes it, not taste.
    static let boxWidth: CGFloat = 56

    var body: some View {
        // The form puts the name beside the slider when the inspector is wide enough and above
        // it when not, as Keynote's inspector has it; a hand-built stack instead confused the
        // contrast audit about the rows around it.
        //
        // The slider and the box are named by their modifiers alone: with a hidden label of their own as
        // well, VoiceOver says both, "Opacity, Opacity" (#1028).
        LabeledContent(title) {
            HStack {
                slider
                    .labelsHidden()
                    .frame(minWidth: 120, maxWidth: .infinity)
                    .accessibilityLabel(title)
                    .accessibilityValue(spokenValue)
                    .accessibilityIdentifier(identifier ?? "")
                NumberField(
                    "", value: shownValue, fractionDigits: 0...scale.fractionDigits,
                    step: scale.keyStep(sliderStep: step), range: scale.shown(range)
                )
                .labelsHidden()
                // A grouped form draws its fields borderless, which beside a slider reads as a
                // label; the border says the value can be typed.
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: Self.boxWidth)
                .accessibilityLabel(unit.isEmpty ? title : "\(title) in \(spokenUnit)")
                .accessibilityIdentifier(identifier.map { "\($0).value" } ?? "")
                if !unit.isEmpty {
                    Text(unit).foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder var slider: some View {
        let label = EmptyView()
        let tracked = Binding(
            get: { value },
            set: {
                drag.last = $0
                value = $0
            })
        Group {
            switch (step, minimumLabel, maximumLabel) {
            case (let step?, let low?, let high?):
                Slider(value: tracked, in: range, step: step) {
                    label
                } minimumValueLabel: {
                    Text(low)
                } maximumValueLabel: {
                    Text(high)
                } onEditingChanged: {
                    dragged($0)
                }
            case (nil, let low?, let high?):
                Slider(value: tracked, in: range) {
                    label
                } minimumValueLabel: {
                    Text(low)
                } maximumValueLabel: {
                    Text(high)
                } onEditingChanged: {
                    dragged($0)
                }
            case (let step?, _, _):
                Slider(value: tracked, in: range, step: step) {
                    label
                } onEditingChanged: {
                    dragged($0)
                }
            default:
                Slider(value: tracked, in: range) {
                    label
                } onEditingChanged: {
                    dragged($0)
                }
            }
        }
        .onDisappear { drag.finish(value: $value) }
    }

    /// A drag is one undo step (#243, #634). Grouping by event made it one only while every value
    /// arrived inside the slider's mouse-down; one that arrived after it was a step of its own, and
    /// ⌘Z undid that and left the drag. So nothing is recorded during the drag, and when it ends
    /// (a turn of the run loop later, for a value sent after letting go) the value goes back to
    /// where it started and on to where it ended, recorded once.
    private func dragged(_ editing: Bool) {
        if editing {
            drag.begin(from: value, undo: undoManager)
        } else {
            let binding = $value
            let drag = drag
            DispatchQueue.main.async { MainActor.assumeIsolated { drag.finish(value: binding) } }
        }
    }

    /// The box edits the value as shown; only a commit reaches the project.
    var shownValue: Binding<Double> {
        Binding(get: { scale.shown(value) }, set: { value = scale.stored($0, in: range) })
    }

    var spokenValue: String {
        let shown = scale.shown(value).formatted(.number.precision(.fractionLength(0...scale.fractionDigits)))
        return unit.isEmpty ? shown : "\(shown) \(spokenUnit)"
    }

    /// VoiceOver reads a unit symbol as a symbol ("percent sign"); say it as a word.
    var spokenUnit: String {
        switch unit {
        case "%": "percent"
        case "°": "degrees"
        case "s": "seconds"
        case "×": "times"
        case "Mbit/s": "megabits per second"
        default: unit
        }
    }
}

/// A number field that can be empty, meaning "unset" — no trim limit, no fixed bound. Writes on
/// Return or losing focus, as `NumberField` does (#205).
struct OptionalNumberField: View {
    let title: String
    @Binding var value: Double?
    let placeholder: String
    /// Told whether the field holds typing not yet written.
    var typing: ((Bool) -> Void)?

    private static let fractionDigits = 3

    @State private var draft: Double?
    @State private var pending = false
    @State private var taken = 0
    @FocusState private var focused: Bool

    init(_ title: String, value: Binding<Double?>, placeholder: String, typing: ((Bool) -> Void)? = nil) {
        self.title = title
        self.typing = typing
        _value = value
        _draft = State(initialValue: value.wrappedValue)
        self.placeholder = placeholder
    }

    var body: some View {
        TextField(
            title,
            value: $draft,
            format: .number.precision(.fractionLength(0...Self.fractionDigits)),
            prompt: Text(placeholder)
        )
        .focused($focused)
        .onSubmit(commit)
        .onChange(of: draft) { _, new in
            guard focused else { return }
            pending = TypedNumber.isTyped(new, over: value, fractionDigits: Self.fractionDigits)
        }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onChange(of: value) { _, new in
            guard !pending, new != draft else { return }
            draft = new
            taken += 1
        }
        .fieldUndo(taken: taken)
        .onChange(of: pending) { _, now in typing?(now) }
        .onDisappear {
            commit()
            typing?(false)
        }
        .onKeyPress(.escape) {
            guard pending else { return .ignored }
            draft = value
            pending = false
            focused = false
            return .handled
        }
    }

    private func commit() {
        guard pending else { return }
        pending = false
        value = draft
    }
}

/// A text field that edits a draft and writes it to the project once: on Return, or when focus
/// leaves the field (#205).
///
/// Bound straight to the model, a `TextField` writes on every key press, and every write is an
/// undo step and a recompile — renaming an object took fourteen undos to take back, and a corner
/// name was trimmed between the word and the space after it. Escape abandons the draft.
///
/// Takes the same `Binding` a `TextField` would, and only calls its setter on commit, so adopting
/// it is a change of type and nothing else.
struct CommittingTextField: View {
    let title: String
    @Binding var text: String
    let prompt: Text?
    let axis: Axis

    @State private var draft = ""
    /// Whether the draft holds typing that has not been written yet. Tracked rather than worked
    /// out by comparing with `text`, because a commit on focus loss and one on disappearing can
    /// both see the value from before the first of them wrote.
    @State private var pending = false
    @State private var taken = 0
    /// How many times Return was pressed. SwiftUI goes on calling the `onSubmit` a field had when its words last
    /// changed: a weather chosen while the tyres were being typed was written back with them by Return, from the
    /// conditions as they had been. `onChange` calls today's (#1055).
    @State private var returns = 0
    @FocusState private var focused: Bool

    init(_ title: String, text: Binding<String>, prompt: Text? = nil, axis: Axis = .horizontal) {
        self.title = title
        _text = text
        _draft = State(initialValue: text.wrappedValue)
        self.prompt = prompt
        self.axis = axis
    }

    var body: some View {
        TextField(title, text: $draft, prompt: prompt, axis: axis)
            .focused($focused)
            .onSubmit { returns += 1 }
            .onChange(of: returns) { commit() }
            .onChange(of: draft) { _, new in if focused { pending = new != text } }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            // Escape abandons the edit and ends it, as it does when renaming in the Finder. Ending
            // it matters: while the field is still being edited, ⌘Z belongs to the field and would
            // bring the abandoned typing back.
            .onKeyPress(.escape) {
                guard pending else { return .ignored }
                draft = text
                pending = false
                focused = false
                return .handled
            }
            // Undo, and edits made elsewhere, show in the field while nobody is typing in it.
            .onChange(of: text) { _, new in
                guard !pending, new != draft else { return }
                draft = new
                taken += 1
            }
            .fieldUndo(taken: taken)
            // A selection change can take the field away while it is focused; what was typed still
            // belongs to the thing it was typed for.
            .onDisappear(perform: commit)
    }

    private func commit() {
        guard pending else { return }
        pending = false
        text = draft
    }
}

/// Wraps a control for an overridable property with a badge showing whether the segment at the
/// playhead sets it, and a button to inherit it again.
struct OverrideRow<Content: View>: View {
    let editor: EditorModel
    let object: DisplayObject
    let property: OverridableProperty
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack {
            content()
            if let segment = editor.editingSegment {
                if editor.isOverriddenHere(property, object.id) {
                    Button {
                        editor.resetOverride(property, object.id)
                    } label: {
                        Label(
                            "Set in \(segment.label.isEmpty ? "this segment" : segment.label)", systemImage: "pin.fill"
                        )
                        .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accentColor)
                    .help("Set in \(segment.label.isEmpty ? "this segment" : segment.label). Click to inherit instead.")
                } else {
                    Image(systemName: "pin.slash").foregroundStyle(.secondary)
                        .help("Inherited from earlier segments; editing sets it for this segment.")
                        .accessibilityLabel("Inherited")
                }
            }
        }
    }
}

/// A slider drag under way: where it started, the last value it sent, and the undo manager whose
/// recording it holds off until it ends (#634).
@MainActor final class SliderDrag {
    private var start: Double?
    var last: Double?
    private var undo: UndoManager?

    func begin(from value: Double, undo: UndoManager?) {
        guard start == nil else { return }
        start = value
        last = nil
        self.undo = undo
        undo?.disableUndoRegistration()
    }

    /// Puts the value back to where the drag started without recording it, then on to where it
    /// ended as one step. Safe to call twice, and when no drag is under way.
    func finish(value: Binding<Double>) {
        guard let start else { return }
        self.start = nil
        let end = last
        last = nil
        if end != nil { value.wrappedValue = start }
        undo?.enableUndoRegistration()
        undo = nil
        if let end { value.wrappedValue = end }
    }
}
