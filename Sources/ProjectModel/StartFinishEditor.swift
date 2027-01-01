import Foundation
import Observation
import TelemetryKit

/// What **Start/Finish and Sectors…** edits (#934): what times one session's laps — the laps its file has,
/// its circuit's line, or a line of its own — and where that last one is; or the start and the finish it is timed in runs
/// between (`StartFinishEditor+Runs.swift`, #1021).
///
/// The choice says whose line is on the map, and so whose is placed or moved: with the circuit's chosen it is the
/// circuit's (`circuitMove`), which its other sessions are timed by too, and with a line of its own this session's
/// alone. The sectors are always the circuit's (`StartFinishEditor+Sectors.swift`). Each change is a step of the sheet's Undo. Cancel and Done take those steps away again, and Done is one
/// step of the Logbook's.
@MainActor @Observable
public final class StartFinishEditor {
    public typealias Choice = SessionTiming.Source

    /// What a step of Undo puts back.
    struct State: Equatable {
        /// `nil` until something is chosen, for a session nothing times yet.
        var choice: Choice?
        /// The session's own line, kept while another choice is in force, so that choosing it again has it back.
        var own: LapLineSpec?
        /// The circuit's line is the one kept now, and not the one that timed the session, where that is another.
        var takesLineNow: Bool
        /// The circuit's line where it was placed or moved to here.
        var moved: LapLineSpec?
        /// How many first crossings of the circuit's line this session leaves out: its own, whoever's the line.
        var crossings: Int
        /// The circuit's sectors, with gates placed for them kept while they are cut another way.
        var sectors: SectorSpec
        /// Timed in runs, from `start` to `finish`, which are kept while it is in laps, as the rest is while in runs.
        var isInRuns = false
        var start: LapLineSpec?
        var finish: LapLineSpec?

        mutating func move(to line: LapLineSpec) {
            (moved, crossings) = (line, line.ignoreFirstCrossings)
        }

        /// Whether it times the session, and the circuit, as `other` does, however either is split.
        func times(as other: State) -> Bool {
            guard isInRuns == other.isInRuns else { return false }
            guard !isInRuns else { return start == other.start && finish == other.finish }
            var same = self
            (same.sectors, same.start, same.finish) = (other.sectors, other.start, other.finish)
            return same == other
        }
    }

    /// Why the circuit's line is not the one that timed the session.
    public enum OtherLine: Hashable, Sendable {
        case moved
        /// The session is filed under a configuration, or the usual layout, with another line (#983).
        case ofConfiguration(String?)

        public var words: String {
            switch self {
            case .moved: "It has moved since it timed this session."
            case .ofConfiguration(let name?):
                "\(name) has another line than the one that timed this session."
            case .ofConfiguration(nil):
                "The usual layout has another line than the one that timed this session."
            }
        }
    }

    /// The circuit's line as it is now; `nil` where none is kept.
    private let lineNow: LapLineSpec?
    /// Whose it is, of the circuit's configurations.
    private let circuitConfiguration: String?
    /// The configuration the session is filed under, which gets the circuit's line that is moved here.
    let configuration: String?
    /// The app knows the circuit, so a line can be kept for it.
    public let knowsCircuit: Bool
    /// The file has laps, or a start gate that gives some.
    public let hasFileLaps: Bool
    /// What times the session now; `nil` when nothing does, or nobody knows.
    public let timing: SessionTiming?

    var state: State {
        didSet { changes += 1 }
    }
    /// How the sheet opened, the circuit's sectors as they are now with it.
    let opened: State
    /// What the arrow keys move on the map.
    public var selected = Selection.line

    /// Counts what is done to it, Undo's steps and those of a drag too.
    @ObservationIgnored public private(set) var changes = 0

    /// Cancel or Done has closed the sheet.
    @ObservationIgnored public private(set) var isClosed = false

    /// The sheet's undo manager, set by the sheet when it appears.
    @ObservationIgnored public weak var undoManager: UndoManager?

    /// `choosing` is what is chosen already, for a sheet opened to see to the circuit's line: nothing has changed
    /// by it until something else has. `runs` are the lines of a session in runs. It opens on what the session
    /// has: on `fileRuns`, the lines its file recorded, only where nothing has timed it yet, as the caller says by
    /// giving them (#1021).
    public init(
        timing: SessionTiming?, hasFileLaps: Bool, circuit: (line: LapLineSpec, configuration: String?)?,
        sectors: SectorSpec = SectorSpec(), configuration: String? = nil, knowsCircuit: Bool = false,
        choosing: Choice? = nil, runs: RunLines? = nil, fileRuns: RunLines? = nil
    ) {
        self.timing = timing
        self.hasFileLaps = hasFileLaps
        self.configuration = configuration
        self.knowsCircuit = knowsCircuit
        let noted = timing?.source == .circuit ? timing : nil
        lineNow = circuit?.line
        circuitConfiguration = circuit?.configuration
        if let circuit, let line = noted?.line, !line.isSameLine(as: circuit.line) {
            otherLine = noted?.configuration == circuit.configuration ? .moved : .ofConfiguration(circuit.configuration)
        } else {
            otherLine = nil
        }
        // As the session is timed, whatever its circuit has now; nothing chosen for one that nothing times.
        let opened = State(
            choice: choosing ?? timing?.source, own: timing?.source == .own ? timing?.line : nil,
            takesLineNow: noted == nil, crossings: (noted?.line ?? circuit?.line)?.ignoreFirstCrossings ?? 0,
            sectors: sectors, isInRuns: runs != nil, start: runs?.start, finish: runs?.finish)
        self.opened = opened
        var first = opened
        if runs == nil, timing == nil, choosing == nil, let fileRuns {
            (first.isInRuns, first.start, first.finish) = (true, fileRuns.start, fileRuns.finish)
        }
        state = first
    }

    // MARK: - Reading

    public var choice: Choice? { state.choice }

    /// Set where the circuit's line now is another than the one that timed the session, which the sheet opens on:
    /// timing the session by it is for the driver to choose.
    public let otherLine: OtherLine?

    /// The circuit's line that choosing the circuit's has: where it was moved to here, else the one that timed the
    /// session until the driver says to take the one there is now.
    public var circuitLine: LapLineSpec? {
        (state.moved ?? (state.takesLineNow ? lineNow : timing?.line ?? lineNow))?.leavingOut(state.crossings)
    }

    /// Whether the circuit's line is taken as it is now.
    public var takesLineNow: Bool { state.takesLineNow }

    /// Whether taking the line there is now is to be offered: not once the circuit's is moved here, as there is
    /// then only the one.
    public var offersLineNow: Bool { !isInRuns && otherLine != nil && state.choice == .circuit && state.moved == nil }

    /// Said at the foot of the sheet while the line on the map is the one that timed the session and the circuit has
    /// another by now: where that is, and that moving the one on the map moves the circuit's from there to here, or
    /// gives the session's configuration one where it goes by the usual layout's.
    public var whereLineIsNow: String? {
        guard !isInRuns else { return nil }
        // Taken away since (#934).
        if state.choice == .circuit, lineNow == nil, state.moved == nil, timing?.source == .circuit, knowsCircuit {
            return "\(configuration ?? "The circuit") has no line now. This is the one that timed the session, and "
                + "moving it gives \(configuration ?? "the circuit") one again, here."
        }
        guard offersLineNow, !state.takesLineNow, let lineNow, let line else { return nil }
        let place = lineNow.words(from: line)
        if let configuration, circuitConfiguration == nil {
            return "The usual layout's line is now \(place). Moving this one gives \(configuration) a line here."
        }
        return "\(configuration ?? "The circuit")'s line is now \(place), and moving this one brings it here."
    }

    /// Where Done puts the circuit's line, for every session there that is timed by it; `nil` when it leaves it
    /// where it is.
    public var circuitMove: LapLineSpec? {
        guard !isInRuns, state.choice == .circuit, state.moved != nil, let line = circuitLine else { return nil }
        return lineNow.map(line.isSameLine) == true ? nil : line
    }

    /// What Done changes of the circuit, which its other sessions go by; `nil` when it leaves it as it is.
    public var circuitEdit: CircuitEdit? {
        let edit = CircuitEdit(line: circuitMove, sectors: changedSectors)
        return edit == CircuitEdit() ? nil : edit
    }

    public struct CircuitEdit: Hashable, Sendable {
        public var line: LapLineSpec?
        public var sectors: SectorSpec?

        public init(line: LapLineSpec? = nil, sectors: SectorSpec? = nil) {
            (self.line, self.sectors) = (line, sectors)
        }
    }

    /// Whose of the circuit's configurations `circuitEdit` is kept for; `nil` for the usual layout.
    public var movedConfiguration: String? { configuration }

    /// Whether moving the line gives the session's configuration one of its own, the usual layout's staying.
    public var givesConfigurationItsLine: Bool {
        circuitMove != nil && configuration != nil && lineNow != nil && circuitConfiguration == nil
    }

    /// Whether the circuit can be given the session's own line: **Use This Line for the Circuit**.
    public var canUseOwnForCircuit: Bool {
        guard !isInRuns, state.choice == .own, knowsCircuit, let own = state.own else { return false }
        return lineNow.map(own.isSameLine) != true
    }

    /// The line that times the laps as the sheet stands; `nil` for the file's laps, and before one is placed. In runs,
    /// the start.
    public var line: LapLineSpec? {
        guard !isInRuns else { return state.start }
        return switch state.choice {
        case .circuit: circuitLine
        case .own: state.own
        case .file, nil: nil
        }
    }

    /// Whether `choice` can be made: a line of its own always can, being placed on the map, and so can the
    /// circuit's where the app knows the circuit.
    public func canChoose(_ choice: Choice) -> Bool {
        switch choice {
        case .file: hasFileLaps
        case .circuit: knowsCircuit || circuitLine != nil
        case .own: true
        }
    }

    /// What is to time the session, split as its circuit's sectors are, or are made here; `nil` while there is no line.
    /// One left as it was says what it said, its sectors too: they are not read again unasked. But where Done moves the
    /// circuit's line and changes its sectors, the session is read for both, though that line timed it already.
    public var result: SessionTiming? {
        guard !isInRuns else { return nil }
        let made: SessionTiming
        let sectors = state.sectors
        switch (state.choice, line) {
        case (.file, _): made = .file(sectors: sectors)
        case (.circuit, let line?): made = .circuit(line, configuration: whose, sectors: sectors)
        case (.own, let line?): made = .own(line, sectors: sectors)
        default: return nil
        }
        guard made.timesAs(timing), circuitMove == nil || changedSectors == nil else {
            // The gates of its file stay that until others are chosen here.
            return changedSectors == nil ? made.keepingFileSectors(of: timing) : made
        }
        return timing
    }

    /// Whose of the circuit's configurations the line it has is.
    private var whose: String? {
        if circuitMove != nil { return configuration }
        // The line that timed it, which may be another's than the circuit has now.
        return state.moved == nil && !state.takesLineNow ? timing?.configuration : circuitConfiguration
    }

    /// Whether Done has anything to do.
    public var hasChanged: Bool { changesTiming || changedSectors != nil }

    /// Whether Done times the session another way, or moves its circuit's line.
    /// From runs to laps it does whatever the laps are by, which may still be to choose.
    public var changesTiming: Bool {
        guard !isInRuns, !opened.isInRuns else { return !state.times(as: opened) }
        return state.choice != nil && !state.times(as: opened) && (result != timing || circuitMove != nil)
    }

    /// What Done is called in Edit ▸ Undo.
    public var editName: String {
        guard changedSectors == nil else {
            return LogbookEditName.changingTiming(line: changesTiming, sectors: true)
        }
        if isInRuns { return opened.isInRuns ? "Change Start and Finish" : "Time in Runs" }
        if opened.isInRuns, circuitMove == nil { return "Time in Laps" }
        return state.choice == .own || circuitMove != nil
            ? LogbookEditName.changingTiming(line: true, sectors: false) : "Change Lap Timing"
    }

    // MARK: - Changing it, each undoable

    /// Has `choice` time the session. A line of its own begins where the line in force is, and one for a circuit
    /// that has none where the session's own is; else where `proposed` says.
    public func choose(_ choice: Choice, proposed: LapLineSpec? = nil) {
        guard canChoose(choice), choice != state.choice else { return }
        var next = state
        next.choice = choice
        if choice == .own, next.own == nil { next.own = line ?? opened.start ?? proposed }
        if choice == .circuit, circuitLine == nil, let first = state.own ?? proposed { next.move(to: first) }
        change("Change Lap Timing", to: next)
    }

    /// Puts the line at `line`'s place and heading, as wide as it was: **Place Start/Finish Here**, a click on
    /// the track, or **Suggest from the Data**.
    public func place(_ line: LapLineSpec, name: String = "Place Start/Finish") {
        guard !isInRuns else { return place(line, as: .line) }
        var placed = line
        if let now = self.line ?? (choiceOfFirstLine == .circuit ? circuitLine : nil) {
            placed.halfWidthMeters = now.halfWidthMeters
            placed.headingToleranceDegrees = now.headingToleranceDegrees
            placed.ignoreFirstCrossings = now.ignoreFirstCrossings
        }
        change(name, to: having(placed))
        selected = .line
    }

    /// The line on the map at `line`: the circuit's or the session's own, whichever is chosen. While neither is,
    /// it is a first line (`choiceOfFirstLine`).
    private func having(_ line: LapLineSpec) -> State {
        if let inRuns = having(line, as: .line) { return inRuns }
        var next = state
        next.choice = choiceOfNextChange
        guard next.choice == .circuit else {
            next.own = line
            return next
        }
        // Another count alone leaves the circuit's line where it is.
        if circuitLine.map(line.isSameLine) == true {
            next.crossings = line.ignoreFirstCrossings
        } else {
            next.move(to: line)
        }
        return next
    }

    /// Whose line the next change on the map is of: the one chosen, or a first line's.
    public var choiceOfNextChange: Choice { state.choice.flatMap { $0 == .file ? nil : $0 } ?? choiceOfFirstLine }

    /// Whose a line placed now is, while there is none on the map to say it.
    public var wordsBeforePlacing: String? {
        guard !isInRuns, line == nil else { return nil }
        guard knowsCircuit else {
            return "The app does not know this circuit, so a line placed here is this session's alone."
        }
        guard choiceOfNextChange == .circuit else {
            let kept = configuration == circuitConfiguration ? "The circuit's" : "The usual layout's"
            return "A line placed here is this session's alone. \(kept) stays where it is."
        }
        return "\(configuration ?? "The circuit") has no line yet. The first one placed is "
            + "\(configuration ?? "the circuit")'s."
    }

    /// Whose a first line is, placed while the file's laps or nothing time the session: the circuit's where no line
    /// times that configuration's sessions, neither its own nor the usual layout's, so that it changes no laps there
    /// are; else the session's. The one place that says so.
    private var choiceOfFirstLine: Choice {
        .ofFirstLine(knowsCircuit: knowsCircuit, circuitHasLine: lineNow != nil)
    }

    /// Places the line that was looked for when `changes` was `asked`, unless it is late (`isLate`).
    @discardableResult
    public func placeSuggested(_ line: LapLineSpec, asked: Int, isTyping: Bool) -> Bool {
        guard !isLate(asked: asked, isTyping: isTyping) else { return false }
        place(line, name: "Suggest Start/Finish")
        return true
    }

    /// Whether what was asked for when `changes` was `asked` comes too late: something was changed meanwhile, or is
    /// being typed (`isTyping`) and would be put on top of it, or the sheet is closed.
    public func isLate(asked: Int, isTyping: Bool) -> Bool { isClosed || isTyping || asked != changes }

    /// A field of the line changed, or the line moved by the arrow keys.
    public func set(_ line: LapLineSpec, name: String) { change(name, to: having(line)) }

    /// Moves the line `east` and `north`, metres.
    public func nudge(east: Double, north: Double) {
        guard let line else { return }
        set(line.moved(east: east, north: north), name: "Move \(title(of: .line))")
    }

    /// Turns the line by `degrees`, clockwise, from `heading` where it has none of its own.
    public func turn(by degrees: Double, from heading: Double) {
        guard let line else { return }
        set(line.turned(by: degrees, from: heading), name: "Turn \(title(of: .line))")
    }

    // MARK: - Dragging: one step of Undo for the whole drag

    @ObservationIgnored private var dragStart: State?

    /// Has the line at `line` while it is dragged; `endDrag(name:)` makes the drag one step.
    public func drag(to line: LapLineSpec) { drag(to: having(line)) }

    func drag(to next: State) {
        if dragStart == nil { dragStart = state }
        state = next
    }

    public func endDrag(name: String) {
        guard let start = dragStart else { return }
        dragStart = nil
        if start != state { registerUndo(back: start, name: name) }
    }
}

// MARK: - The circuit's line, taken or given

extension StartFinishEditor {
    /// **Use This Line for the Circuit**: the circuit's line goes where the session's own is, and times it.
    public func useOwnForCircuit() {
        guard canUseOwnForCircuit, let own = state.own else { return }
        var next = state
        next.choice = .circuit
        next.move(to: own)
        change("Use This Line for the Circuit", to: next)
    }

    /// Takes the circuit's line as it is now, or again as it was when it timed the session.
    public func takeLineNow(_ takes: Bool) {
        guard otherLine != nil else { return }
        var next = state
        next.takesLineNow = takes
        change("Change Lap Timing", to: next)
    }
}

// MARK: - Undo

extension StartFinishEditor {
    func change(_ name: String, to next: State) {
        guard next != state else { return }
        let before = state
        state = next
        registerUndo(back: before, name: name)
    }

    private func registerUndo(back to: State, name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                let (now, gates) = (editor.state, editor.gates.count)
                editor.state = to
                // A gate chosen is known by its place, which is another's once there are more or fewer.
                if editor.gates.count != gates { editor.selected = .line }
                editor.selectOneThereIs()
                editor.registerUndo(back: now, name: name)
            }
        }
        undoManager.setActionName(name)
    }

    /// Takes the sheet's steps off the Undo stack, on Cancel and on Done. A field that commits what was typed as
    /// it goes puts none there after this.
    public func close() {
        isClosed = true
        undoManager?.removeAllActions(withTarget: self)
        undoManager = nil
    }
}

extension SessionTiming {
    /// Whether it times a session as `other` does, whatever the sectors its laps were split into.
    func timesAs(_ other: SessionTiming?) -> Bool {
        source == other?.source && line == other?.line && configuration == other?.configuration
    }
}

extension LapLineSpec {
    /// This `east` and `north` of where it is, metres.
    func moved(east: Double, north: Double) -> LapLineSpec {
        var moved = self
        moved.latitude += north / 110_540
        moved.longitude += east / (111_320 * max(cos(moved.latitude * .pi / 180), 1e-9))
        return moved
    }

    /// This turned by `degrees`, clockwise, from `heading` where it has none of its own.
    func turned(by degrees: Double, from heading: Double) -> LapLineSpec {
        var turned = self
        let now = (turned.headingDegrees ?? heading) + degrees
        turned.headingDegrees = (now.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return turned
    }

    /// Where it is, seen from `other`: "42 m north-east of this one".
    func words(from other: LapLineSpec) -> String {
        let north = (latitude - other.latitude) * 110_540
        let east = (longitude - other.longitude) * 111_320 * cos(other.latitude * .pi / 180)
        let meters = (north * north + east * east).squareRoot()
        guard meters >= 1 else { return "where this one is, with another heading or width" }
        let ways = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
        let turn = (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        return "\(Int(meters.rounded())) m \(ways[Int((turn / 45).rounded()) % 8]) of this one"
    }
}
