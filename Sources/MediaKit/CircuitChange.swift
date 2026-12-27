import Foundation
import ProjectModel
import TelemetryKit

/// A circuit's start/finish line placed or moved, its sectors changed, or both (#934).
public struct CircuitChange: Sendable {
    /// The turns of the circuit, or of one of its configurations, pinned to their bends in the same step, where the
    /// line would have them counted another way.
    public struct Pinned: Sendable {
        /// `LogbookFilter.circuitKey`, of the configuration whose turns they are.
        public var key: String
        public var turns: [TurnName]
        /// The definition to begin, where there is none.
        public var fresh: TrackDefinition?

        public init(key: String, turns: [TurnName], fresh: TrackDefinition? = nil) {
            (self.key, self.turns, self.fresh) = (key, turns, fresh)
        }
    }

    /// `LogbookFilter.circuitKey`, of the configuration it is kept for.
    public var key: String
    /// What the circuit is called, with its configuration.
    public var title: String
    /// `nil` for what stays as it is.
    public var line: LapLineSpec?
    public var sectors: SectorSpec?
    /// Takes the line away, with none in its place.
    public var removesLine = false
    /// `sectors` are three equal parts because none are chosen any more.
    public var removesSectors = false
    /// The line says how many first crossings to leave out too, and is not a place alone.
    public var isLineWhole = false
    /// The turns and the edges of a file that was imported, and whose it is; those it has none of stay.
    public var imported: TrackDefinition?
    /// Who what it gives the circuit is owed to, whichever part that is.
    public var credit: String?
    public var pinned: [Pinned]
    /// The definition to begin, for a circuit with none.
    public var fresh: TrackDefinition?

    public init(
        key: String, title: String, line: LapLineSpec? = nil, sectors: SectorSpec? = nil, pinned: [Pinned] = [],
        fresh: TrackDefinition? = nil
    ) {
        (self.key, self.title, self.line, self.sectors) = (key, title, line, sectors)
        (self.pinned, self.fresh) = (pinned, fresh)
    }

    public var changesLine: Bool { line != nil || removesLine }
    public var changesTurns: Bool { imported?.hasTurns == true }
    public var changesEdges: Bool { imported?.edges != nil }

    /// The definitions it writes.
    var keys: [String] { [key] + pinned.map(\.key).filter { $0 != key } }
}

// MARK: - From the circuit's card (#934)

extension CircuitChange {
    /// `file`, which someone handed the driver, in place of what is `kept` for its circuit; `nil` where it says nothing
    /// else. Turns and edges it has none of are the driver's own still, and so is the plan. A file with no line and
    /// sectors that are nobody's choice says nothing of either, nor does one that has no word of sectors (`saysSectors`).
    public static func importing(
        _ file: TrackDefinition, saysSectors: Bool = true, over kept: TrackDefinition?, title: String,
        fresh: TrackDefinition
    ) -> CircuitChange? {
        var change = CircuitChange(key: file.id, title: title, fresh: fresh)
        (change.isLineWhole, change.credit) = (true, file.credit)
        if let line = file.startFinish, line != kept?.startFinish { change.line = line }
        if saysSectors, file.startFinish != nil || file.sectors.cut != SectorSpec(),
            file.sectors.cut != (kept?.sectors.cut ?? SectorSpec())
                || (file.sectorsChosen == true && kept?.hasChosenSectors != true)
        {
            change.sectors = file.sectors.cut
            // Three equal parts that nobody chose, as in a file of an earlier build, are none chosen here either.
            change.removesSectors = !file.hasChosenSectors
        }
        var rest = file
        if kept?.hasSameTurns(as: file) == true { (rest.turnNames, rest.cornerLabels) = ([], []) }
        // Edges that are not sound are none.
        rest.edges = file.edges?.sanitised()
        if let edges = rest.edges, kept?.edges?.isSamePlaces(as: edges) == true { rest.edges = nil }
        if rest.hasTurns || rest.edges != nil { change.imported = rest }
        return change.changesLine || change.sectors != nil || change.imported != nil ? change : nil
    }

    /// The line and the sectors that came with the app, in place of those `kept`; `nil` where they are those.
    public static func usingBuiltIn(_ shipped: TrackDefinition, over kept: TrackDefinition?, title: String)
        -> CircuitChange?
    {
        guard let line = shipped.startFinish else { return nil }
        var change = CircuitChange(key: shipped.id, title: title)
        (change.isLineWhole, change.credit) = (true, shipped.credit)
        if line != kept?.startFinish { change.line = line }
        if shipped.sectors.cut != kept?.sectors.cut || shipped.hasChosenSectors != kept?.hasChosenSectors {
            change.sectors = shipped.sectors
            change.removesSectors = !shipped.hasChosenSectors
        }
        return change.changesLine || change.sectors != nil ? change : nil
    }

    /// No line and no sectors for a circuit the app came with none for; `nil` where there are none.
    public static func removing(from kept: TrackDefinition, title: String) -> CircuitChange? {
        var change = CircuitChange(key: kept.id, title: title)
        change.removesLine = kept.startFinish != nil
        if kept.hasChosenSectors { (change.sectors, change.removesSectors) = (SectorSpec(), true) }
        return change.changesLine || change.sectors != nil ? change : nil
    }
}
