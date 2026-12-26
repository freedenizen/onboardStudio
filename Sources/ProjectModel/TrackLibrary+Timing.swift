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
    ///
    /// `turns` are names pinned to the bends in the same step, in place of a list by position: for a line that
    /// would have them counted another way (`TurnPins`).
    public func setTiming(
        line: LapLineSpec? = nil, sectors: SectorSpec? = nil, turns: [TurnName]? = nil, id: String,
        fresh: () -> TrackDefinition? = { nil }
    ) throws {
        let kept = definition(id: id)
        guard var definition = kept ?? fresh() else { return }
        if let line { definition.startFinish = line }
        if let sectors { definition.sectors = sectors }
        if let turns { (definition.turnNames, definition.cornerLabels) = (turns, []) }
        if let kept {
            guard definition != kept else { return }
        } else {
            guard definition.startFinish != nil || definition.sectors != SectorSpec() else { return }
        }
        try keepWhole(definition)
    }

    /// Puts the line and the sectors of the definition filed under `id` back to those of `earlier`, the
    /// definition as it was before they were set: the undo of `setTiming`. Whatever else has been kept for
    /// the circuit since stays; with no `earlier`, a definition that was only its line and sectors goes.
    /// `withTurns` puts the turns back too, where they were pinned with the line.
    public func restoreTiming(of earlier: TrackDefinition?, withTurns: Bool = false, id: String) throws {
        guard var definition = definition(id: id) ?? earlier else { return }
        definition.startFinish = earlier?.startFinish
        definition.sectors = earlier?.sectors ?? SectorSpec()
        if withTurns {
            definition.turnNames = earlier?.turnNames ?? []
            definition.turnsSetByHand = earlier?.turnsSetByHand ?? false
            definition.cornerLabels = earlier?.cornerLabels ?? []
        }
        try putBack(definition, id: id, existed: earlier != nil)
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
