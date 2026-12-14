import Foundation

/// What a circuit's card in the Logbook says of its turns (#819): how many there are, how many
/// have a name of their own, and whether the list was set by hand in Name Turns….
///
/// After Done the card used to look exactly as it had before, so nothing showed that the names
/// were kept. The line stands on the card for as long as it is true, changes as soon as the sheet
/// is done with, and goes back with Edit ▸ Undo Name Turns.
///
/// A turn whose label is only a number is numbered, not named (#870): Name Turns… types each
/// corner's count into its field, so Done after retyping one turn keeps the others' numbers too,
/// and the card used to call them all named.
public enum CircuitTurnsLine {
    /// The line for the circuit kept as `definition`, whose best session found `turns` corners on
    /// its best lap; `turns` is `nil` when that is not known (no lap, or corners not read yet).
    public static func make(definition: TrackDefinition?, turns: Int?) -> String? {
        let pinned = definition?.turnNames ?? []
        let setByHand = definition?.turnsSetByHand == true && !pinned.isEmpty
        // The names pinned to bends; a definition from before them named its corners by a list.
        let labels =
            pinned.isEmpty
            ? (definition?.cornerLabels ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            : pinned.map(\.label)
        let named = labels.filter { !isNumber($0) }.count
        return wording(turns: turns, named: named, numbered: labels.count - named, setByHand: setByHand)
    }

    /// Whether `label` is a number alone — "4", not "3a" or "Carousel". Digits of any script, and
    /// nothing else: "½", "Ⅳ" and "①" are names a circuit might give a turn, not counts.
    public static func isNumber(_ label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        // Decimal digits (Unicode's Nd): `Character.isWholeNumber` is true of "Ⅳ" and "①" too.
        return !trimmed.isEmpty
            && trimmed.unicodeScalars.allSatisfy { $0.properties.numericType == .decimal }
    }

    /// The words: "12 turns found on the laps; 4 named, the rest numbered.", "12 turns, set by hand and all named.";
    /// `nil` when there is nothing to say — no lap and no label. `named` counts the turns with a
    /// name of their own, `numbered` those kept with a number alone.
    public static func wording(turns: Int?, named: Int, numbered: Int = 0, setByHand: Bool) -> String? {
        if setByHand {
            // A turn set by hand is one only with a label (`TurnEditor.result`).
            let total = named + numbered
            let count = total == 1 ? "1 turn" : "\(total) turns"
            if numbered == 0 {
                return total == 1 ? "1 turn, set by hand and named." : "\(count), set by hand and all named."
            }
            if named == 0 { return "\(count), set by hand and numbered; none named yet." }
            return "\(count), set by hand; \(named) named, the rest numbered."
        }
        guard let turns else {
            guard named > 0 else {
                guard numbered > 0 else { return nil }
                return numbered == 1 ? "1 turn numbered." : "\(numbered) turns numbered."
            }
            return named == 1 ? "1 turn named." : "\(named) turns named."
        }
        guard turns > 0 else { return "The laps here find no turns; add them with Name Turns…" }
        let found = turns == 1 ? "1 turn found on the laps" : "\(turns) turns found on the laps"
        // A name kept for a turn this lap does not find — another configuration's, another lap's —
        // is not one of these turns.
        let named = min(named, turns)
        switch named {
        case 0: return "\(found), numbered; none named yet."
        case turns: return turns == 1 ? "\(found), named." : "\(found), all named."
        default: return "\(found); \(named) named, the rest numbered."
        }
    }
}
