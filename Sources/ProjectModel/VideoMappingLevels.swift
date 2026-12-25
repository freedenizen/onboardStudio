import Foundation

/// A data file whose copy of the Logbook's attribute mapping has been replaced (#933), and the attributes
/// that are mapped another way since.
public struct MappingRefresh: Hashable, Sendable {
    public let input: InputID
    public let roles: Set<String>
}

/// Which of a video's data files are mapped in the video and which in the Logbook (#933): what the
/// Attributes window lists under the video's name.
public struct VideoMappingLevels: Hashable, Sendable {
    /// Files whose mapping is changed here: those with a chain of their own, and those that keep a copy of
    /// the mapping of a session this Logbook does not have.
    public var files: [InputID] = []
    /// Files mapped in the Logbook, each with its session there.
    public var followers: [InputID: UUID] = [:]
    /// Whether the video has a level of its own: a file here reads it, or it has something in it.
    public var hasVideoLevel = false

    public init() {}
}

extension Project {
    /// Takes the mapping in force in the Logbook for every data file that follows it. `inForce` is asked for
    /// a session of the Logbook, and gives `nil` for one it does not have: the file keeps its copy.
    ///
    /// It is no step of Undo: the mapping is the Logbook's, whose own Undo takes it back.
    public mutating func followMappings(_ inForce: (UUID) -> AttributeMappingTable?) -> [MappingRefresh] {
        var changes: [MappingRefresh] = []
        for index in inputs.indices {
            guard let copy = inputs[index].dataSettings?.logbookMapping,
                let session = inputs[index].dataSettings?.logbookEntryID, let now = inForce(session), now != copy
            else { continue }
            inputs[index].changeDataSettings { $0.logbookMapping = now }
            changes.append(MappingRefresh(input: inputs[index].id, roles: copy.roles(differingFrom: now)))
        }
        return changes
    }

    /// Lets a data file follow its session's mapping from here on, with `table` its copy. What the file set
    /// for itself is read no more, and goes.
    public mutating func followMapping(_ id: InputID, copy table: AttributeMappingTable) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].changeDataSettings {
            $0.logbookMapping = table
            $0.attributeMappings = AttributeMappingTable()
        }
    }

    /// `isInLogbook` says whether the Logbook has a session.
    public func mappingLevels(isInLogbook: (UUID) -> Bool) -> VideoMappingLevels {
        var levels = VideoMappingLevels()
        levels.hasVideoLevel = !settings.attributeMappings.isEmpty
        for input in dataInputs {
            guard let settings = input.dataSettings else { continue }
            if settings.logbookMapping == nil {
                levels.hasVideoLevel = true
            } else if let session = settings.logbookEntryID, isInLogbook(session) {
                levels.followers[input.id] = session
                continue
            }
            levels.files.append(input.id)
        }
        return levels
    }

    /// Whether a data file just added, a session of the Logbook, follows its mapping. Not one the driver
    /// has mapped already, and not one added beside a file that reads the mapping set for this video: that
    /// one is in use, and says it is for every file of the video.
    public func takesMappingFromLogbook(_ id: InputID, notYetEntered: Set<InputID> = []) -> Bool {
        guard let new = input(id)?.dataSettings, new.logbookMapping == nil, !new.hasOwnMapping else { return false }
        guard !settings.attributeMappings.isEmpty else { return true }
        return !dataInputs.contains {
            $0.id != id && !notYetEntered.contains($0.id) && $0.dataSettings?.logbookMapping == nil
        }
    }
}

extension DataInputSettings {
    /// Whether anything is set for this file itself, in the attribute mapping or column by column as
    /// versions before that did.
    var hasOwnMapping: Bool { !attributeMappings.isEmpty || !roleOverrides.isEmpty || !unitOverrides.isEmpty }

    /// Whether the file could be read through the Logbook's mapping as the Logbook reads it. Not while columns
    /// have a meaning set by an old version, which wins over any mapping; and not a RaceChrono archive read as
    /// before its numbered channels had names (#789), where a mapping by name finds nothing.
    public func canFollowMapping(isArchive: Bool) -> Bool {
        logbookMapping == nil && roleOverrides.isEmpty && unitOverrides.isEmpty
            && !(isArchive && legacyNumberedChannels)
    }
}

extension Input {
    mutating func changeDataSettings(_ change: (inout DataInputSettings) -> Void) {
        guard case .data(var settings) = kind else { return }
        change(&settings)
        kind = .data(settings)
    }
}

extension AttributeMapping {
    /// The same mapping, whichever way it says that the column is not turned round.
    func says(_ other: AttributeMapping) -> Bool {
        var (one, two) = (self, other)
        if one.reversed == false { one.reversed = nil }
        if two.reversed == false { two.reversed = nil }
        return one == two
    }
}

extension AttributeMappingTable {
    /// The attributes the two tables map in different ways.
    public func roles(differingFrom other: AttributeMappingTable) -> Set<String> {
        Set(rows.keys).union(other.rows.keys).filter { !self[$0].says(other[$0]) }
    }
}

// MARK: - The question before an older video follows

/// What Follow the Logbook's Mapping… asks when the two are not the same (#933): whether the session takes
/// the video's mapping, or the video the Logbook's.
public struct MappingQuestion: Hashable, Sendable {
    /// The attributes they map in different ways.
    public let roles: Set<String>
    /// The session's own table with which the Logbook reads it as the video does. `nil` when there is none:
    /// a session cannot leave to the data what its car, or all sessions, set.
    public let own: AttributeMappingTable?
}

extension LogbookMappings {
    /// The question to ask before a file read through `here` follows the mapping of `entry`; `nil` when
    /// they are the same.
    public func questionToFollow(_ here: AttributeMappingTable, entry: LogbookEntry) -> MappingQuestion? {
        let roles = here.roles(differingFrom: inForce(for: entry))
        guard !roles.isEmpty else { return nil }
        let above = inForce(forCar: entry.car)
        var own: AttributeMappingTable? = entry.ownMapping
        for role in roles {
            guard let row = here[role].ownRow(over: above[role]) else {
                own = nil
                break
            }
            own?[role] = row
        }
        return MappingQuestion(roles: roles, own: own)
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
