import Foundation
import TelemetryKit

/// A circuit's start/finish line and sectors, set from the Logbook and put back (#934). They are changed by
/// themselves, so that the turns, the edges and the plan kept for the circuit stay as they are.
extension TrackLibrary {
    /// Keeps `line` and `sectors` on the definition filed under `id`, or on `fresh()` when there is none.
    /// Either left out stays as it is. Nothing is written that is as it was, nor a new definition that
    /// would have neither a line nor sectors of its own.
    ///
    /// A line can be placed and moved this way and not taken off. A session that the line should not time
    /// says so itself, by its file's laps or a line of its own; and a copy of a shipped definition with
    /// nothing left on it reads as the shipped one, line and all (`composed(_:over:)`).
    ///
    /// A line or sectors other than the shipped definition's make a definition of the driver's own, as naming
    /// its turns does. Ones that are the shipped definition's again leave no copy of it behind.
    public func setTiming(
        line: LapLineSpec? = nil, sectors: SectorSpec? = nil, id: String, fresh: () -> TrackDefinition? = { nil }
    ) throws {
        let kept = definition(id: id)
        guard var definition = kept ?? fresh() else { return }
        if let line { definition.startFinish = line }
        if let sectors { definition.sectors = sectors }
        if let kept {
            guard definition != kept else { return }
        } else {
            guard definition.startFinish != nil || definition.sectors != SectorSpec() else { return }
        }
        try keepWhole(definition)
    }

    /// Puts the line and the sectors of the definition filed under `id` back to those of `earlier`, the
    /// definition as it was before they were set: the undo of `setTiming`. Whatever else has been kept for
    /// the circuit since stays; with no `earlier`, a definition that was only its line and sectors goes. Either of
    /// the two can be left as it is, where that one was not set, or was set again since.
    public func restoreTiming(
        of earlier: TrackDefinition?, id: String, line: Bool = true, sectors: Bool = true
    ) throws {
        guard var definition = definition(id: id) ?? earlier else { return }
        if line { definition.startFinish = earlier?.startFinish }
        if sectors { definition.sectors = earlier?.sectors ?? SectorSpec() }
        try putBack(definition, id: id, existed: earlier != nil)
    }

    /// Pins `turns` to their bends in place of a list by position, for a line that would have them counted another
    /// way (`TurnPins`): on the definition filed under `id`, or on `fresh()`. Turns named since are the driver's, and
    /// stay. `restoreTurns(of:id:)` undoes it.
    public func pinTurns(_ turns: [TurnName], id: String, fresh: () -> TrackDefinition? = { nil }) throws {
        guard var definition = definition(id: id) ?? fresh(), definition.turnNames.isEmpty else { return }
        (definition.turnNames, definition.cornerLabels) = (turns, [])
        try keepWhole(definition)
    }

    /// Makes `change` to the definitions filed under `ids`, or, where it throws half-way, none of it.
    public func whole(_ ids: [String], _ change: () throws -> Void) throws {
        let before = ids.map { ($0, definition(id: $0)) }
        do {
            try change()
        } catch {
            for (id, definition) in before where self.definition(id: id) != definition {
                if let definition { try? keepWhole(definition) } else { try? remove(id: id) }
            }
            throw error
        }
    }

    /// Writes the definition filed under `id`, part of which has been put back to what it was. One that did
    /// not exist then goes when nothing is left on it.
    func putBack(_ definition: TrackDefinition, id: String, existed: Bool) throws {
        if !existed, !definition.hasGeometry, definition.plan == nil, definition.edges == nil {
            try remove(id: id)
        } else {
            try keepWhole(definition)
        }
    }

    /// Writes `definition` as the driver's own; or, when it is the shipped one but for a plan and edges, as
    /// those laid over it.
    private func keepWhole(_ definition: TrackDefinition) throws {
        if let shipped = shippedDefinition(under: definition) {
            try saveOver(shipped, definition)
        } else {
            try save(definition)
        }
    }
}
