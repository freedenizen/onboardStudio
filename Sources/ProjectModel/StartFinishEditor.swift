import Foundation
import Observation
import TelemetryKit

/// What **Start/Finish and Sectors…** edits (#934): what times one session's laps — the laps its file has,
/// its circuit's line, or a line of its own — and where that last one is.
///
/// Placing or moving a line makes it the session's own: the circuit's stays where it is, and with it every
/// other session there. Each change is a step of the sheet's Undo. Cancel and Done take those steps away
/// again, and Done is one step of the Logbook's.
@MainActor @Observable
public final class StartFinishEditor {
    public typealias Choice = SessionTiming.Source

    /// What a step of Undo puts back.
    private struct State: Equatable {
        /// `nil` until something is chosen, for a session nothing times yet.
        var choice: Choice?
        /// The session's own line, kept while another choice is in force, so that choosing it again has it back.
        var own: LapLineSpec?
        /// The circuit's line is the one kept now, and not the one that timed the session, where that is another.
        var takesLineNow: Bool
    }

    /// Why the circuit's line is not the one that timed the session.
    public enum OtherLine: Hashable, Sendable {
        case moved
        /// The session is filed under a configuration, or the usual layout, with another line (#983).
        case ofConfiguration(String?)

        public var words: String {
            switch self {
            case .moved: "The circuit's line has moved since it timed this session."
            case .ofConfiguration(let name?):
                "\(name) has another start/finish line than the one that timed this session."
            case .ofConfiguration(nil):
                "The usual layout has another start/finish line than the one that timed this session."
            }
        }
    }

    /// The circuit's line as it is now, or as it was when it timed the session, if none is kept any more.
    private let lineNow: LapLineSpec?
    /// Whose it is, of the circuit's configurations.
    private let circuitConfiguration: String?
    /// The file has laps, or a start gate that gives some.
    public let hasFileLaps: Bool
    /// The circuit's sectors as they are now, which a session timed again takes.
    private let sectors: SectorSpec
    /// What times the session now; `nil` when nothing does, or nobody knows.
    public let timing: SessionTiming?

    private var state: State {
        didSet { changes += 1 }
    }

    /// Counts what is done to it, Undo's steps and those of a drag too.
    @ObservationIgnored public private(set) var changes = 0

    /// Cancel or Done has closed the sheet.
    @ObservationIgnored public private(set) var isClosed = false

    /// The sheet's undo manager, set by the sheet when it appears.
    @ObservationIgnored public weak var undoManager: UndoManager?

    public init(
        timing: SessionTiming?, hasFileLaps: Bool, circuit: (line: LapLineSpec, configuration: String?)?,
        sectors: SectorSpec = SectorSpec()
    ) {
        self.timing = timing
        self.hasFileLaps = hasFileLaps
        self.sectors = sectors
        let noted = timing?.source == .circuit ? timing : nil
        lineNow = circuit?.line ?? noted?.line
        circuitConfiguration = circuit == nil ? noted?.configuration : circuit?.configuration
        if let circuit, let line = noted?.line, line != circuit.line {
            otherLine = noted?.configuration == circuit.configuration ? .moved : .ofConfiguration(circuit.configuration)
        } else {
            otherLine = nil
        }
        // As the session is timed, whatever its circuit has now; nothing chosen for one that nothing times.
        state = State(
            choice: timing?.source, own: timing?.source == .own ? timing?.line : nil, takesLineNow: noted == nil)
    }

    // MARK: - Reading

    public var choice: Choice? { state.choice }

    /// Set where the circuit's line now is another than the one that timed the session, which the sheet opens on:
    /// timing the session by it is for the driver to choose.
    public let otherLine: OtherLine?

    /// The circuit's line that choosing the circuit's has: the one that timed the session until the driver says
    /// to take the one there is now.
    public var circuitLine: LapLineSpec? { state.takesLineNow ? lineNow : timing?.line ?? lineNow }

    /// Whether the circuit's line is taken as it is now.
    public var takesLineNow: Bool { state.takesLineNow }

    /// The line that times the laps as the sheet stands; `nil` for the file's laps, and before one is placed.
    public var line: LapLineSpec? {
        switch state.choice {
        case .circuit: circuitLine
        case .own: state.own
        case .file, nil: nil
        }
    }

    /// Whether `choice` can be made: a line of its own always can, being placed on the map.
    public func canChoose(_ choice: Choice) -> Bool {
        switch choice {
        case .file: hasFileLaps
        case .circuit: circuitLine != nil
        case .own: true
        }
    }

    /// What is to time the session, split as its circuit's sectors are now; `nil` while there is no line. One
    /// left as it was says what it said, its sectors too: they are not read again unasked.
    public var result: SessionTiming? {
        // The line that timed it: nothing of it is the circuit's of now.
        if state.choice == .circuit, !state.takesLineNow { return timing }
        let made: SessionTiming
        switch (state.choice, line) {
        case (.file, _): made = .file(sectors: sectors)
        case (.circuit, let line?): made = .circuit(line, configuration: circuitConfiguration, sectors: sectors)
        case (.own, let line?): made = .own(line, sectors: sectors)
        default: return nil
        }
        return made.timesAs(timing) ? timing : made
    }

    /// Whether Done has anything to do.
    public var hasChanged: Bool { state.choice != nil && result != timing }

    /// What Done is called in Edit ▸ Undo.
    public var editName: String {
        state.choice == .own ? LogbookEditName.changingTiming(line: true, sectors: false) : "Change Lap Timing"
    }

    // MARK: - Changing it, each undoable

    /// Has `choice` time the session. A line of its own begins where the line in force is, else where
    /// `proposed` says.
    public func choose(_ choice: Choice, proposed: LapLineSpec? = nil) {
        guard canChoose(choice), choice != state.choice else { return }
        var next = state
        next.choice = choice
        if choice == .own, next.own == nil { next.own = line ?? proposed }
        change("Change Lap Timing", to: next)
    }

    /// Takes the circuit's line as it is now, or again as it was when it timed the session.
    public func takeLineNow(_ takes: Bool) {
        guard otherLine != nil else { return }
        var next = state
        next.takesLineNow = takes
        change("Change Lap Timing", to: next)
    }

    /// Puts the line at `line`'s place and heading, as wide as it was: **Place Start/Finish Here**, a click on
    /// the track, or **Suggest from the Data**.
    public func place(_ line: LapLineSpec, name: String = "Place Start/Finish") {
        var placed = line
        if let now = self.line {
            placed.halfWidthMeters = now.halfWidthMeters
            placed.headingToleranceDegrees = now.headingToleranceDegrees
            placed.ignoreFirstCrossings = now.ignoreFirstCrossings
        }
        change(name, to: own(placed))
    }

    private func own(_ line: LapLineSpec) -> State {
        State(choice: .own, own: line, takesLineNow: state.takesLineNow)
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
    public func set(_ line: LapLineSpec, name: String) { change(name, to: own(line)) }

    /// Moves the line `east` and `north`, metres.
    public func nudge(east: Double, north: Double) {
        guard var moved = line else { return }
        moved.latitude += north / 110_540
        moved.longitude += east / (111_320 * max(cos(moved.latitude * .pi / 180), 1e-9))
        set(moved, name: "Move Start/Finish")
    }

    /// Turns the line by `degrees`, clockwise, from `heading` where it has none of its own.
    public func turn(by degrees: Double, from heading: Double) {
        guard var turned = line else { return }
        let now = (turned.headingDegrees ?? heading) + degrees
        turned.headingDegrees = (now.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        set(turned, name: "Turn Start/Finish")
    }

    // MARK: - Dragging: one step of Undo for the whole drag

    @ObservationIgnored private var dragStart: State?

    /// Has the line at `line` while it is dragged; `endDrag(name:)` makes the drag one step.
    public func drag(to line: LapLineSpec) {
        if dragStart == nil { dragStart = state }
        state = own(line)
    }

    public func endDrag(name: String) {
        guard let start = dragStart else { return }
        dragStart = nil
        if start != state { registerUndo(back: start, name: name) }
    }

    // MARK: - Undo

    private func change(_ name: String, to next: State) {
        guard next != state else { return }
        let before = state
        state = next
        registerUndo(back: before, name: name)
    }

    private func registerUndo(back to: State, name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                let now = editor.state
                editor.state = to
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
