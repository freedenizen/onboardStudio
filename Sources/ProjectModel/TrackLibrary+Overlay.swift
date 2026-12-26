import Foundation

// What a driver's file is when it says nothing of the circuit's shape and the app ships a definition of it:
// something laid over the shipped one, and not in place of it (#918).
//
// Edges are measured with nobody asking, and a plan is the driver's and not the circuit's. Neither may stop a
// correction to the shipped start/finish, sectors or turns from being seen, as a copy of the whole would.
extension TrackLibrary {
    /// The file `stored` in the driver's folder as the library gives it: itself, or `shipped` with the
    /// plan and the edges of `stored` on it when those are all that `stored` has.
    static func composed(_ stored: TrackDefinition, over shipped: TrackDefinition?) -> TrackDefinition {
        guard var definition = shipped, !stored.hasGeometry else { return stored }
        definition.plan = stored.plan
        definition.edges = stored.edges ?? definition.edges
        // Whose those edges are, beside who the shipped definition is owed to (#934).
        definition.credit = TrackCredit.joined(definition.credit, stored.credit)
        return definition
    }

    /// Changes the plan or the edges kept under `id`, on the driver's own definition if there is one, else
    /// over the shipped one, else on `fresh()`. Nothing is written that is as it was; and a file over a
    /// shipped definition that no longer holds anything goes.
    func keep(
        under id: String, fresh: () -> TrackDefinition? = { nil }, _ change: (inout TrackDefinition) -> Void
    ) throws {
        let stored = try? Self.read(from: url(for: id))
        guard let shipped = builtInDefinition(id: id), stored?.hasGeometry != true else {
            guard let before = stored ?? fresh() else { return }
            var after = before
            change(&after)
            if after != before { try save(after) }
            return
        }
        let before = stored.map { Self.composed($0, over: shipped) } ?? shipped
        var after = before
        change(&after)
        if after != before { try saveOver(shipped, after) }
    }

    /// Keeps `definition`, which is `shipped` but for its plan, its edges and who those are owed to, as those alone.
    ///
    /// Having no edges where the shipped definition has some cannot be said that way: that is the driver's
    /// decision against the shipped file, and makes a definition of their own.
    func saveOver(_ shipped: TrackDefinition, _ definition: TrackDefinition) throws {
        guard definition.edges != nil || shipped.edges == nil else { return try save(definition) }
        let edges = definition.edges == shipped.edges ? nil : definition.edges
        let credit = TrackCredit.leaving(out: shipped.credit, of: definition.credit)
        guard definition.plan != nil || edges != nil || credit != nil else { return try remove(id: definition.id) }
        var over = TrackDefinition(
            circuitID: shipped.circuitID, configuration: shipped.configuration, name: shipped.name,
            latitude: shipped.latitude, longitude: shipped.longitude, plan: definition.plan, edges: edges)
        over.credit = credit
        try save(over)
    }

    /// The shipped definition `definition` is, if it is one but for its plan, its edges and who it is owed to.
    func shippedDefinition(under definition: TrackDefinition) -> TrackDefinition? {
        guard let shipped = builtInDefinition(id: definition.id) else { return nil }
        var other = definition
        other.plan = shipped.plan
        other.edges = shipped.edges
        other.credit = shipped.credit
        other.modified = shipped.modified
        return other == shipped ? shipped : nil
    }
}
