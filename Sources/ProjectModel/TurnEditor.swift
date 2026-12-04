import Foundation
import Observation
import TelemetryKit

/// What Name Turns… edits (#550, #794): the circuit's turns on its best lap, each with its name,
/// and where each is — which the driver can change by adding a turn the laps did not find, moving
/// one, or removing one they added.
///
/// Until a turn is added or moved the sheet only names the corners the laps find, as it always
/// did, and Done keeps the names alone. After that the list is the circuit's turns, set by hand
/// (`TrackDefinition.turnsSetByHand`): every session there is measured at them and nothing else.
///
/// Each change to where the turns are is a step of the sheet's Undo; the names are text fields,
/// which undo their own typing. Cancel and Done take those steps away again, and Done is one step
/// of the Logbook's Undo, Name Turns.
@MainActor @Observable
public final class TurnEditor {
    /// One turn in the sheet: what it is called and where on the lap it is.
    public struct Turn: Identifiable, Equatable, Sendable {
        public let id: UUID
        public var label: String
        /// What the field shows when it is empty: the corner's count, or the turns either side.
        public var placeholder: String
        /// The point of `path` at the apex.
        public var apex: Int
        /// How far the turn reaches back from its apex, and on, metres.
        public var before: Double
        public var after: Double
        /// The corner the laps find that this turn is, 1-based in driving order; `nil` for a turn
        /// the driver added, which the laps do not find.
        public var found: Int?

        public var isAdded: Bool { found == nil }
    }

    /// The best lap, every `step` metres.
    public let path: CornerDetector.Path
    /// The names as they were, from the circuit's definition.
    public let pinned: [TurnName]
    /// Turns of a list set before that this lap does not pass: kept as they were.
    private let elsewhere: [TurnName]

    public private(set) var turns: [Turn]
    /// Whether the list is the circuit's turns, set by hand; it becomes so when a turn is added
    /// or moved, and stays so.
    public private(set) var setByHand: Bool
    /// The turn the keyboard moves, and Add Turn adds after.
    public var selected: Turn.ID?

    /// The sheet's undo manager, set by the sheet when it appears.
    @ObservationIgnored public weak var undoManager: UndoManager?

    /// The editor for the corners `found` on the lap along `path`, named by `pinned` (and the list
    /// `legacy` of a definition from before names were pinned), or for the turns already set by
    /// hand when `setByHand`.
    public init(path: CornerDetector.Path, found: [Corner], pinned: [TurnName], legacy: [String], setByHand: Bool) {
        self.path = path
        self.pinned = pinned
        let handSet = setByHand && !pinned.isEmpty
        self.setByHand = handSet
        func apexIndex(_ corner: Corner) -> Int {
            min(max(Int((corner.apexDistance / path.step).rounded()), 0), path.count - 1)
        }
        if handSet {
            // The list as set, each turn where this lap passes it, and marked found when it is
            // one of the corners the laps find on their own.
            let placed = pinned.map { HandSetTurns.corner(for: $0, on: path) }
            elsewhere = zip(pinned, placed).filter { $0.1 == nil }.map(\.0)
            let pins = found.compactMap { TurnName(label: "·", corner: $0) }
            turns = zip(pinned, placed).compactMap { pin, corner -> Turn? in
                guard let corner else { return nil }
                let match = CornerNaming.match([corner], to: pins)[0]
                let reach = HandSetTurns.reach(of: pin)
                return Turn(
                    id: UUID(), label: pin.label, placeholder: pin.label, apex: apexIndex(corner), before: reach.before,
                    after: reach.after, found: match.map { $0 + 1 })
            }
            .sorted { $0.apex < $1.apex }
        } else {
            elsewhere = []
            let names = CornerNaming.names(for: found, pinned: pinned, legacy: legacy)
            turns = zip(found, names).enumerated().map { index, pair in
                let (corner, name) = pair
                return Turn(
                    // A counted corner starts with its count typed in, so naming one turn 3a does not
                    // leave the rest unnamed; one called by its neighbours starts blank, as the
                    // driver left it.
                    id: UUID(), label: name.source == .between ? "" : name.label, placeholder: name.label,
                    apex: apexIndex(corner), before: max(0, corner.apexDistance - corner.startDistance),
                    after: max(0, corner.endDistance - corner.apexDistance), found: index + 1)
            }
            .sorted { $0.apex < $1.apex }
        }
    }

    // MARK: - What Done keeps

    /// The turn names to keep for the circuit, and whether they are its turns set by hand.
    public func result(found: [Corner]) -> (names: [TurnName], setByHand: Bool) {
        guard setByHand else {
            // Only names: the corners stay the ones the laps find (#550).
            let labels = found.indices.map { index in turns.first { $0.found == index + 1 }?.label ?? "" }
            return (CornerNaming.naming(found, as: labels, pinned: pinned), false)
        }
        // A turn left blank is not one of the circuit's turns, as before.
        let named = turns.compactMap { turn -> TurnName? in
            let label = turn.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { return nil }
            return HandSetTurns.turn(label: label, apex: turn.apex, before: turn.before, after: turn.after, on: path)
        }
        return (named + elsewhere, true)
    }

    // MARK: - Reading

    /// The turn with `id`'s place in the list.
    public func index(of id: Turn.ID?) -> Int? { id.flatMap { id in turns.firstIndex { $0.id == id } } }

    /// Metres into the lap of the turn's apex.
    public func distance(of turn: Turn) -> Double { path.distances[turn.apex] }

    /// Which way `turn` goes over its reach: "left", "right", or "straight" for one that barely turns.
    public func direction(of turn: Turn) -> String {
        let probe = HandSetTurns.corner(
            for: HandSetTurns.turn(label: "·", apex: turn.apex, before: turn.before, after: turn.after, on: path),
            on: path)
        guard let change = probe?.headingChangeDegrees, abs(change) >= 10 else { return "straight" }
        return change > 0 ? "right" : "left"
    }

    /// The point of the lap at `metres` from the start, wrapped round a closed lap.
    public func point(atMetres metres: Double) -> Int {
        let index = Int((metres / path.step).rounded())
        return path.offset(0, by: index) ?? min(max(index, 0), path.count - 1)
    }

    /// A name for a turn added after `turn`: 3 → 3a, 3a → 3b, 3A → 3B; else nothing.
    public static func suggestedLabel(after label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last else { return "" }
        if last.isNumber { return trimmed + "a" }
        guard last.isLetter, let scalar = last.unicodeScalars.first, scalar.isASCII,
            trimmed.dropLast().last?.isNumber == true,
            let next = Unicode.Scalar(scalar.value + 1), CharacterSet.letters.contains(next)
        else { return "" }
        return String(trimmed.dropLast()) + String(Character(next))
    }

    /// Names the turn `id`: what its field types, which undoes its own typing.
    public func setLabel(_ label: String, of id: Turn.ID) {
        guard let index = index(of: id) else { return }
        turns[index].label = label
    }

    // MARK: - Changing where the turns are, each undoable

    /// Adds a turn at the point `apex` of the lap, selected, as one step of Undo: Add Turn.
    @discardableResult
    public func addTurn(at apex: Int) -> Turn.ID {
        let previous = turns.last { $0.apex <= apex } ?? turns.last
        let label = previous.map { Self.suggestedLabel(after: $0.label.isEmpty ? $0.placeholder : $0.label) } ?? ""
        let reach = reachForAddedTurn(at: apex)
        let turn = Turn(
            id: UUID(), label: label, placeholder: label.isEmpty ? "Turn" : label, apex: apex, before: reach,
            after: reach, found: nil)
        change("Add Turn") {
            turns.append(turn)
            turns.sort { $0.apex < $1.apex }
        }
        selected = turn.id
        return turn.id
    }

    /// Adds a turn halfway from the selected turn to the next one — after the last turn, halfway
    /// round to the first — or halfway along the lap when there is none.
    @discardableResult
    public func addTurnAfterSelected() -> Turn.ID {
        guard let index = index(of: selected) ?? turns.indices.last else {
            return addTurn(at: path.count / 2)
        }
        let from = distance(of: turns[index])
        let next =
            turns.indices.contains(index + 1) ? distance(of: turns[index + 1]) : distance(of: turns[0]) + path.length
        return addTurn(at: point(atMetres: (from + next) / 2))
    }

    /// Moves the turn `id` to the point `apex` of the lap, as one step of Undo: Move Turn.
    public func move(_ id: Turn.ID, to apex: Int) {
        guard let index = index(of: id), turns[index].apex != apex else { return }
        change("Move Turn") {
            turns[index].apex = apex
            turns.sort { $0.apex < $1.apex }
        }
    }

    /// Moves the selected turn `steps` points along the lap — back for a negative count.
    public func nudgeSelected(by steps: Int) {
        guard let index = index(of: selected), let apex = path.offset(turns[index].apex, by: steps) else { return }
        move(turns[index].id, to: apex)
    }

    /// Takes away the turn `id`, one the driver added, as one step of Undo: Remove Turn.
    public func remove(_ id: Turn.ID) {
        guard let index = index(of: id), turns[index].isAdded else { return }
        change("Remove Turn") { turns.remove(at: index) }
        if selected == id { selected = nil }
    }

    // MARK: - Dragging: one step of Undo for the whole drag

    /// The turns as they were when a drag began.
    @ObservationIgnored private var dragStart: (turns: [Turn], setByHand: Bool)?

    /// Moves the turn `id` to `apex` while it is dragged; `endDrag()` makes the drag one step.
    public func drag(_ id: Turn.ID, to apex: Int) {
        guard let index = index(of: id) else { return }
        if dragStart == nil { dragStart = (turns, setByHand) }
        guard turns[index].apex != apex else { return }
        turns[index].apex = apex
        turns.sort { $0.apex < $1.apex }
        setByHand = true
    }

    public func endDrag() {
        guard let start = dragStart else { return }
        dragStart = nil
        guard start.turns.map(\.apex) != turns.map(\.apex) else { return }
        registerUndo(back: start, name: "Move Turn")
    }

    // MARK: - Undo

    private func change(_ name: String, _ body: () -> Void) {
        let before = (turns, setByHand)
        body()
        setByHand = true
        registerUndo(back: before, name: name)
    }

    private func registerUndo(back to: (turns: [Turn], setByHand: Bool), name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                let now = (editor.turns, editor.setByHand)
                editor.restore(to)
                editor.registerUndo(back: now, name: name)
            }
        }
        undoManager.setActionName(name)
    }

    /// The turns as they were, keeping each turn's name as it is now: a name is a text field's,
    /// which undoes its own typing.
    private func restore(_ state: (turns: [Turn], setByHand: Bool)) {
        turns = state.turns.map { turn in
            var turn = turn
            if let now = turns.first(where: { $0.id == turn.id }) { turn.label = now.label }
            return turn
        }
        setByHand = state.setByHand
        if let selected, index(of: selected) == nil { self.selected = nil }
    }

    /// Takes the sheet's steps off the Undo stack: on Cancel and on Done, after which the Logbook
    /// has its one step, Name Turns.
    public func forgetUndo() {
        undoManager?.removeAllActions(withTarget: self)
    }

    /// How far a turn added at `apex` reaches either way: `HandSetTurns.defaultReachMeters`, or
    /// less where another turn's apex is nearer than twice that.
    private func reachForAddedTurn(at apex: Int) -> Double {
        let here = path.distances[apex]
        let gaps = turns.map { turn -> Double in
            let apart = abs(distance(of: turn) - here)
            return path.isClosed ? min(apart, path.length - apart) : apart
        }
        let nearest = gaps.min() ?? .infinity
        return max(path.step, min(HandSetTurns.defaultReachMeters, nearest / 2))
    }
}
