import Foundation

/// The circuit's sectors in **Start/Finish and Sectors…** (#934): how many, and what divides them. They are the
/// circuit's whatever times the session, so changing them reaches every session there of its configuration.
extension StartFinishEditor {
    /// What the arrow keys move on the map.
    public enum Selection: Hashable, Sendable {
        /// The start/finish line, or the start of runs.
        case line
        /// The finish of runs (#1021).
        case finish
        /// Its place in `gates`.
        case gate(Int)
    }

    /// The most sectors a lap can be asked to be divided into.
    public static let sectorCounts = SectorSpec.counts

    /// Whether they can be changed: at a circuit the app knows, which they are kept for, and for laps.
    public var canChangeSectors: Bool { knowsCircuit && !isInRuns }

    /// The sectors as the sheet has them; nothing of its own divides a run.
    public var sectors: SectorSpec { isInRuns ? SectorSpec() : state.sectors.cut }

    /// The gates, where those are what divides the lap.
    public var gates: [LapLineSpec] { !isInRuns && state.sectors.mode == .manual ? state.sectors.lines : [] }

    /// What Done gives the circuit; `nil` when it leaves them as they are.
    public var changedSectors: SectorSpec? {
        canChangeSectors && sectors != opened.sectors.cut ? sectors : nil
    }

    /// Has the lap divided by `mode`. Gates with none placed yet begin at `proposed`, where the sectors begin now.
    public func divide(by mode: SectorSpec.Mode, proposed: [LapLineSpec] = []) {
        guard canChangeSectors, mode != state.sectors.mode else { return }
        var next = state
        next.sectors.mode = mode
        if mode == .manual, next.sectors.lines.isEmpty { next.sectors.lines = proposed }
        // Out of gates there are as many sectors as they made.
        if state.sectors.mode == .manual { next.sectors.count = Self.count(state.sectors.lines.count + 1) }
        change("Change Sectors", to: next)
        selectOneThereIs()
    }

    /// Has the lap divided into `count`, where no gates do it.
    public func setSectorCount(_ count: Int) {
        guard canChangeSectors, state.sectors.mode != .manual else { return }
        var next = state
        next.sectors.count = Self.count(count)
        change("Change Sectors", to: next)
    }

    private static func count(_ count: Int) -> Int {
        min(max(count, sectorCounts.lowerBound), sectorCounts.upperBound)
    }

    /// Whether a click on the track adds a gate: where they divide the lap and something times it. The start/finish line
    /// is dragged then.
    public var clickAddsGate: Bool {
        canChangeSectors && state.sectors.mode == .manual && (line != nil || choice == .file)
    }

    /// Whether there is room for one more gate.
    public var canAddGate: Bool {
        canChangeSectors && state.sectors.mode == .manual && gates.count + 1 < Self.sectorCounts.upperBound
    }

    /// Puts a gate at `line`, before the one at `index` of `gates`, and has the arrow keys move it.
    public func addGate(_ line: LapLineSpec, at index: Int) {
        guard canAddGate else { return }
        let index = min(max(index, 0), gates.count)
        var next = state
        next.sectors.lines.insert(line.leavingOut(0), at: index)
        change("Add Gate", to: next)
        selected = .gate(index)
    }

    public func removeGate(at index: Int) {
        guard canChangeSectors, gates.indices.contains(index) else { return }
        var next = state
        next.sectors.lines.remove(at: index)
        change("Remove Gate", to: next)
        selected = .line
    }

    /// The state with the gate at `index` at `line`; `nil` where there is none.
    private func having(_ line: LapLineSpec, asGate index: Int) -> State? {
        guard canChangeSectors, gates.indices.contains(index) else { return nil }
        var next = state
        next.sectors.lines[index] = line
        return next
    }

    /// Moves a gate `east` and `north`, metres.
    public func nudgeGate(_ index: Int, east: Double, north: Double) {
        guard gates.indices.contains(index),
            let next = having(gates[index].moved(east: east, north: north), asGate: index)
        else { return }
        change("Move Gate", to: next)
    }

    /// Turns a gate by `degrees`, clockwise, from `heading` where it has none of its own.
    public func turnGate(_ index: Int, by degrees: Double, from heading: Double) {
        guard gates.indices.contains(index),
            let next = having(gates[index].turned(by: degrees, from: heading), asGate: index)
        else { return }
        change("Turn Gate", to: next)
    }

    /// Has a gate at `line` while it is dragged; `endDrag(name:)` makes the drag one step.
    public func dragGate(_ index: Int, to line: LapLineSpec) {
        if let next = having(line, asGate: index) { drag(to: next) }
    }

    // MARK: - The line or a gate, whichever is meant

    /// Where the line or a gate is; `nil` where there is none.
    public func mark(_ mark: Selection) -> LapLineSpec? {
        switch mark {
        case .line: line
        case .finish: isInRuns ? state.finish : nil
        case .gate(let index): gates.indices.contains(index) ? gates[index] : nil
        }
    }

    public func nudge(_ mark: Selection, east: Double, north: Double) {
        switch mark {
        case .line: nudge(east: east, north: north)
        case .finish:
            guard let finish = self.mark(.finish) else { return }
            set(finish.moved(east: east, north: north), as: .finish, name: "Move Finish")
        case .gate(let index): nudgeGate(index, east: east, north: north)
        }
    }

    public func drag(_ mark: Selection, to line: LapLineSpec) {
        switch mark {
        case .line: drag(to: line)
        case .finish: if let next = having(line, as: .finish) { drag(to: next) }
        case .gate(let index): dragGate(index, to: line)
        }
    }

    /// Turns the line or a gate by `degrees`, clockwise, from `heading` where it has none of its own.
    public func turn(_ mark: Selection, by degrees: Double, from heading: Double) {
        switch mark {
        case .line: turn(by: degrees, from: heading)
        case .finish:
            guard let finish = self.mark(.finish) else { return }
            set(finish.turned(by: degrees, from: heading), as: .finish, name: "Turn Finish")
        case .gate(let index): turnGate(index, by: degrees, from: heading)
        }
    }

    /// What the arrow keys moved may be gone, in runs either of the lines: then they move one there is.
    func selectOneThereIs() {
        guard mark(selected) == nil else { return }
        selected = mark(.line) == nil && mark(.finish) != nil ? .finish : .line
    }
}
