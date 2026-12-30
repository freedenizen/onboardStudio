import SwiftUI
import TelemetryKit

/// Chooses the column an attribute is read from (#195).
///
/// A field you can type into, with a menu beside it that filters as you type. A flat pop-up of
/// every column was the obvious control and the wrong one: the reference session has 43 columns
/// and the reference VBOX file 35, so the one being looked for is somewhere in the middle of a
/// list of `analog_1` and `x_rate_of_rotation`. Worse, such a menu scrolls, and what scrolls out
/// is not in the accessibility tree at all — it could not even be selected by name.
///
/// Typing also handles the case a pop-up cannot: naming a column of a file that is not open,
/// which is exactly what setting a global mapping means.
struct SourceColumnField: View {
    /// The column pinned at this level, or `nil` for automatic.
    let pinned: String?
    /// The column it is read from with none pinned here, shown as what automatic amounts to: a level
    /// above's, or the one the importer matched.
    let automatic: String?
    /// Every column the file in view offers.
    let columns: [String]
    /// What tells a column apart, by column: the range of one with no name (#755), and where the
    /// others of a name the file repeats came from (#789). Shown beside the column's name; what is
    /// written is still the name alone.
    var columnDetails: [String: String] = [:]
    /// The columns with no name that behave most like this attribute, best first (#789): the menu
    /// offers them before the rest. Never chosen for the user.
    var likely: [String] = []
    /// What a likely column's menu entry adds, by column, so the order can be trusted: how an
    /// accelerometer axis follows the car (#817).
    var likelyNotes: [String: String] = [:]
    /// The likely columns that follow the car the other way round: chosen from the likeliest, they
    /// are read reversed (#817).
    var reversedLikely: Set<String> = []
    /// Whether the menu offers to read the column reversed, and whether it is: for an attribute
    /// whose sign says which way, such as Lateral G (#817).
    var reversible = false
    var isReversed = false
    let identifier: String
    /// The attribute's name, for what VoiceOver calls the field and its menu.
    let accessibilityName: String
    /// The window's focus, so it can put the keyboard in this field (#200).
    var focus: FocusState<AttributeFocus?>.Binding
    let focusValue: AttributeFocus
    /// A column chosen or typed: read as it is.
    let write: (String?) -> Void
    /// A column chosen from the likeliest, and whether it is read reversed; `write` when not given.
    var writeLikely: ((String, Bool) -> Void)?
    /// Read Reversed turned on or off.
    var setReversed: ((Bool) -> Void)?
    /// Told whether the field holds typing not yet written.
    var typing: ((Bool) -> Void)?

    @State private var text: String = ""
    /// How many times the field took words nobody typed in it, for `fieldUndo`.
    @State private var taken = 0

    private var focused: Bool { focus.wrappedValue == focusValue }
    private var trimmed: String { text.trimmingCharacters(in: .whitespaces) }
    private var isTyping: Bool { focused && trimmed != (pinned ?? "") }

    /// Columns the typed text narrows to, the likely ones first, as both the menu and the
    /// suggestions list them (#789). The mapped column's own name in the field narrows nothing.
    private var matches: SourceColumnList.Matches {
        SourceColumnList.matches(columns, typed: text, mapped: pinned, likely: likely)
    }

    var body: some View {
        HStack(spacing: 2) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                // Where the field is, for the window to give it the keyboard when the focus state
                // alone does not (#817).
                .background(AttributeFieldAnchor(identifier: identifier).accessibilityHidden(true))
                .focused(focus, equals: focusValue)
                .onSubmit { commit() }
                .fieldUndo(taken: taken)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                // Completions as you type, chosen with ↓ and Return, so a column can be picked
                // without leaving the keyboard.
                // The likely columns come first here too, each saying so, as the menu does under
                // its header: typing "canbus" once offered the file's first numbered channel (#789).
                .textInputSuggestions(suggestions, id: \.self) { column in
                    Text(suggestionTitle(of: column)).textInputCompletion(column)
                }
                // Escape abandons what was typed and ends the edit, as `CommittingTextField` does
                // (#205).
                .onKeyPress(.escape) {
                    guard text != (pinned ?? "") else { return .ignored }
                    text = pinned ?? ""
                    focus.wrappedValue = nil
                    return .handled
                }
                .accessibilityLabel("\(accessibilityName), source column")
                .accessibilityIdentifier(identifier)
            Menu {
                Button("Automatic") { set(nil) }
                if reversible {
                    // Turned round for every reader of the attribute: a G axis mounted backwards,
                    // or counted the other way (#817).
                    Toggle("Read Reversed", isOn: Binding(get: { isReversed }, set: { setReversed?($0) }))
                }
                // The likeliest first, under a header that says what they are likely to be: a
                // range alone fits both an engine speed and a brake pressure in the thousands, and
                // the one in view was the one picked (#789).
                if !likelyMatches.isEmpty {
                    Divider()
                    Section("Most Likely for \(accessibilityName)") {
                        ForEach(likelyMatches, id: \.self) { column in
                            Button(likelyTitle(of: column)) { setLikely(column) }
                        }
                    }
                }
                if !otherMatches.isEmpty { Divider() }
                ForEach(otherMatches.prefix(40), id: \.self) { column in
                    Button(title(of: column)) { set(column) }
                }
            } label: {
                // Named by the label's words and shown as its symbol alone, with no
                // `.accessibilityLabel` on the menu: on macOS 27 that modifier made the menu's
                // label the symbol's name, "go down", and a bare `Image` its title too (#769).
                Label("Columns for \(accessibilityName)", systemImage: "chevron.down")
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Choose from the columns of the file")
            .accessibilityIdentifier("\(identifier).menu")
        }
        .onAppear { text = pinned ?? "" }
        // With the keyboard in the field too, unless something is being typed: a mapping taken back by
        // Undo left its column in the field, which wrote it again when the keyboard left (#932).
        .onChange(of: pinned) { old, new in if !focused || trimmed == (old ?? "") { take(new) } }
        .onChange(of: isTyping) { _, now in typing?(now) }
        .onDisappear { typing?(false) }
    }

    /// The likely columns the typed text leaves, in the order of likelihood.
    private var likelyMatches: [String] { matches.likely }

    /// Every other column the typed text leaves, in the file's order.
    private var otherMatches: [String] { matches.others }

    /// Offered while typing, and only then: a list that opened the moment the field was focused
    /// would cover the next row. The likely first, as in the menu.
    private var suggestions: [String] {
        guard focused, !text.isEmpty, !columns.contains(text) else { return [] }
        return Array(matches.all.prefix(12))
    }

    /// A suggestion as it is shown: the menu's title, and for a likely column, that it is likely,
    /// since no header says so here — "canbus_29001 — 780 to 7,150 · 20 Hz · most likely the RPM".
    private func suggestionTitle(of column: String) -> String {
        let hint = SourceColumnList.likelyHint(for: column, among: likelyMatches, attribute: accessibilityName)
        return hint.map { "\(likelyTitle(of: column)) · \($0)" } ?? title(of: column)
    }

    /// A likely column as the menu shows it: its title, and how it follows the car when that is
    /// what put it there — "y_acc — −1.2 to 1.4 · 25 Hz · follows the car's cornering closely ·
    /// reversed" (#817).
    private func likelyTitle(of column: String) -> String {
        likelyNotes[column].map { "\(title(of: column)) · \($0)" } ?? title(of: column)
    }

    /// A likely column chosen: read reversed when it follows the car the other way round.
    private func setLikely(_ column: String) {
        guard let writeLikely else { return set(column) }
        take(column)
        writeLikely(column, reversedLikely.contains(column))
    }

    /// What automatic amounts to, so a field nobody has filled in still says where the numbers
    /// come from (#196).
    private var placeholder: String {
        automatic.map { "Automatic (\($0))" } ?? "Automatic"
    }

    /// A column as the menu shows it: its name, and for one the file gave no name, its range —
    /// "canbus_29001 — 780 to 7,150 · 20 Hz" — which is how the RPM is told from a pedal (#755);
    /// for a name the file repeats, what the others are (#789).
    private func title(of column: String) -> String {
        columnDetails[column].map { "\(column) — \($0)" } ?? column
    }

    private func set(_ column: String?) {
        take(column)
        write(column)
    }

    /// Shows a column nobody typed.
    private func take(_ column: String?) {
        text = column ?? ""
        taken += 1
    }

    /// Committed on submit or on losing focus rather than per keystroke, so typing a column name
    /// is one undoable edit instead of twenty.
    private func commit() {
        guard trimmed != (pinned ?? "") else { return }
        // A likely column taken from the suggestions is read as the menu would read it: reversed
        // when it follows the car the other way round, as its suggestion says (#817).
        if let writeLikely, likelyMatches.contains(trimmed) {
            writeLikely(trimmed, reversedLikely.contains(trimmed))
            return
        }
        write(trimmed.isEmpty ? nil : trimmed)
    }
}
