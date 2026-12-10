import Foundation

/// What a circuit's card in the Logbook says of its turns (#819): how many there are, how many
/// have a name of their own, and whether the list was set by hand in Name Turns….
///
/// After Done the card used to look exactly as it had before, so nothing showed that the names
/// were kept. The line stands on the card for as long as it is true, changes as soon as the sheet
/// is done with, and goes back with Edit ▸ Undo Name Turns.
public enum CircuitTurnsLine {
    /// The line for the circuit kept as `definition`, whose best session found `turns` corners on
    /// its best lap; `turns` is `nil` when that is not known (no lap, or corners not read yet).
    public static func make(definition: TrackDefinition?, turns: Int?) -> String? {
        let pinned = definition?.turnNames ?? []
        let setByHand = definition?.turnsSetByHand == true && !pinned.isEmpty
        // The names pinned to bends; a definition from before them named its corners by a list.
        let named =
            pinned.isEmpty
            ? (definition?.cornerLabels ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            : pinned.count
        return wording(turns: turns, named: named, setByHand: setByHand)
    }

    /// The words: "12 turns found on the laps; 4 named.", "12 turns, set by hand and all named.";
    /// `nil` when there is nothing to say — no lap and no name.
    public static func wording(turns: Int?, named: Int, setByHand: Bool) -> String? {
        if setByHand {
            // A turn set by hand is one only with a name (`TurnEditor.result`), so all are named.
            return named == 1 ? "1 turn, set by hand and named." : "\(named) turns, set by hand and all named."
        }
        guard let turns else {
            guard named > 0 else { return nil }
            return named == 1 ? "1 turn named." : "\(named) turns named."
        }
        guard turns > 0 else { return "The laps here find no turns; add them with Name Turns…" }
        let found = turns == 1 ? "1 turn found on the laps" : "\(turns) turns found on the laps"
        // A name kept for a turn this lap does not find — another configuration's, another lap's —
        // is not one of these turns.
        let named = min(named, turns)
        switch named {
        case 0: return "\(found); none named yet."
        case turns: return turns == 1 ? "\(found), named." : "\(found), all named."
        default: return "\(found); \(named) named."
        }
    }
}
