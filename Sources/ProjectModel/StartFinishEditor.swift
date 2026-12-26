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
    }

    /// The circuit's line as it is now, or as it was when it timed the session, if none is kept any more.
    public let circuitLine: LapLineSpec?
    /// Whose it is, of the circuit's configurations.
    private let circuitConfiguration: String?
    /// The file has laps, or a start gate that gives some.
    public let hasFileLaps: Bool
    /// The circuit's sectors as they are now, which a session timed again takes.
    private let sectors: SectorSpec
    /// What times the session now; `nil` when nothing does, or nobody knows.
    public let timing: SessionTiming?

    private var state: State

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
        circuitLine = circuit?.line ?? noted?.line
        circuitConfiguration = circuit == nil ? noted?.configuration : circuit?.configuration
        // Nothing times it: the first there is that can, and else a line to be placed.
        let first: Choice? = hasFileLaps ? .file : circuitLine == nil ? nil : .circuit
        state = State(choice: timing?.source ?? first, own: timing?.source == .own ? timing?.line : nil)
    }

    // MARK: - Reading

    public var choice: Choice? { state.choice }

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
    public var hasChanged: Bool { result != timing }

    /// The circuit's line has been moved since it timed the session.
    public var circuitLineHasMoved: Bool {
        timing?.source == .circuit && timing?.line != nil && timing?.line != circuitLine
    }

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

    /// Puts the line at `line`'s place and heading, as wide as it was: **Place Start/Finish Here**, a click on
    /// the track, or **Suggest from the Data**.
    public func place(_ line: LapLineSpec, name: String = "Place Start/Finish") {
        var placed = line
        if let now = self.line {
            placed.halfWidthMeters = now.halfWidthMeters
            placed.headingToleranceDegrees = now.headingToleranceDegrees
            placed.ignoreFirstCrossings = now.ignoreFirstCrossings
        }
        change(name, to: State(choice: .own, own: placed))
    }

    /// A field of the line changed, or the line moved by the arrow keys.
    public func set(_ line: LapLineSpec, name: String) { change(name, to: State(choice: .own, own: line)) }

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
        state = State(choice: .own, own: line)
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

    /// Takes the sheet's steps off the Undo stack: on Cancel and on Done.
    public func forgetUndo() { undoManager?.removeAllActions(withTarget: self) }
}

extension SessionTiming {
    /// Whether it times a session as `other` does, whatever the sectors its laps were split into.
    func timesAs(_ other: SessionTiming?) -> Bool {
        source == other?.source && line == other?.line && configuration == other?.configuration
    }
}
