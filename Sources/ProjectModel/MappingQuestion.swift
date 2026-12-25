import Foundation

/// What Follow the Logbook's Mapping… asks when following would change anything (#933): whether the session
/// takes the video's mapping, or the video the Logbook's.
public struct MappingQuestion: Hashable, Sendable {
    /// The attributes the two map in different ways.
    public let roles: Set<String>
    /// The session's own table with which the Logbook reads it as the video does. `nil` when there is none:
    /// a session cannot leave to the data what its car, or all sessions, set.
    public let own: AttributeMappingTable?
    /// Those of `roles` the session has settings of its own for, which keeping the video's replaces.
    public let replaced: Set<String>
    /// Sessions the video draws a lap of, each read another way once the file follows, whatever is answered.
    public let laps: Set<UUID>

    /// Whether the video's mapping is another one, and the session can have it.
    public var canKeep: Bool { !roles.isEmpty && own != nil }

    /// What keeping the video's mapping writes: to the session alone, and no attribute the two agree on.
    public func keeping(on session: UUID) -> LogbookMappingEdit? {
        guard canKeep, let own else { return nil }
        return LogbookMappingEdit(
            at: .session(session), rows: Dictionary(uniqueKeysWithValues: roles.map { ($0, own[$0]) }))
    }
}

extension LogbookMappings {
    /// The question to ask before a file read through `here` follows the mapping of `entry`; `nil` when the
    /// video would be read and shown as it is. `laps` are the sessions the video would read a lap of anew.
    public func questionToFollow(
        _ here: AttributeMappingTable, entry: LogbookEntry, laps: Set<UUID> = []
    ) -> MappingQuestion? {
        let roles = here.roles(differingFrom: inForce(for: entry))
        guard !roles.isEmpty || !laps.isEmpty else { return nil }
        let above = inForce(forCar: entry.car)
        var own: AttributeMappingTable? = entry.ownMapping
        for role in roles {
            guard let row = here[role].ownRow(over: above[role]) else {
                own = nil
                break
            }
            own?[role] = row
        }
        return MappingQuestion(
            roles: roles, own: own, replaced: roles.filter { !entry.ownMapping[$0].isAutomatic }, laps: laps)
    }
}

extension AttributeMapping {
    /// What a level over `inherited` has to set for this to be in force there, and no more; `nil` when
    /// nothing it can set does that.
    func ownRow(over inherited: AttributeMapping) -> AttributeMapping? {
        var own = AttributeMapping()
        if source != inherited.source { own.source = source }
        if sourceUnit != inherited.sourceUnit { own.sourceUnit = sourceUnit }
        if displayUnit != inherited.displayUnit { own.displayUnit = displayUnit }
        if threshold != inherited.threshold { own.threshold = threshold }
        if own.source != nil {
            own.reversed = reversed
        } else if (reversed ?? false) != (inherited.reversed ?? false) {
            own.reversed = reversed ?? false
        }
        return own.resolved(under: inherited).says(self) ? own : nil
    }
}
