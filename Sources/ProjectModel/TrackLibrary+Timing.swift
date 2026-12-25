import Foundation

/// A circuit's start/finish line and sectors, set from the Logbook and put back (#934). They are changed by
/// themselves, so that the turns, the edges and the plan kept for the circuit stay as they are.
extension TrackLibrary {
    /// Keeps `line` and `sectors` on the definition filed under `id`, or on `fresh()` when there is none.
    /// Nothing is written that is as it was.
    ///
    /// A line or sectors other than the shipped definition's make a definition of the driver's own, as naming
    /// its turns does. Ones that are the shipped definition's again leave no copy of it behind.
    public func setTiming(
        line: LapLineSpec?, sectors: SectorSpec, id: String, fresh: () -> TrackDefinition? = { nil }
    ) throws {
        let kept = definition(id: id)
        guard var definition = kept ?? fresh() else { return }
        guard definition.startFinish != line || definition.sectors != sectors else { return }
        definition.startFinish = line
        definition.sectors = sectors
        try keepWhole(definition)
    }

    /// Puts the line and the sectors of the definition filed under `id` back to those of `earlier`, the
    /// definition as it was before they were set: the undo of `setTiming`. Whatever else has been kept for
    /// the circuit since stays; with no `earlier`, a definition that was only its line and sectors goes.
    public func restoreTiming(of earlier: TrackDefinition?, id: String) throws {
        guard var definition = definition(id: id) ?? earlier else { return }
        definition.startFinish = earlier?.startFinish
        definition.sectors = earlier?.sectors ?? SectorSpec()
        try putBack(definition, existed: earlier != nil)
    }

    /// Writes a definition part of which has been put back to what it was. One that did not exist then goes
    /// when nothing is left on it.
    func putBack(_ definition: TrackDefinition, existed: Bool) throws {
        if !existed, !definition.hasGeometry, definition.plan == nil, definition.edges == nil {
            try remove(id: definition.id)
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
