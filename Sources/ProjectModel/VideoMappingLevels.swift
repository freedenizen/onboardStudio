import Foundation

/// A data file whose copy of the Logbook's attribute mapping has been replaced (#933), and the attributes
/// that are mapped another way since.
public struct MappingRefresh: Hashable, Sendable {
    public let input: InputID
    public let roles: Set<String>
}

extension [MappingRefresh] {
    /// Whether the video is marked edited for them. Not when nothing changed, nor for files `added` since it
    /// was last saved, which have marked it already and whose Undo is back to the file.
    public func marksEdited(added: Set<InputID>) -> Bool { !allSatisfy { added.contains($0.input) } }
}

/// Which of a video's data files are mapped in the video and which in the Logbook (#933): what the
/// Attributes window lists under the video's name.
public struct VideoMappingLevels: Hashable, Sendable {
    /// Files whose mapping is changed here: those with a chain of their own, and those that keep a copy with no
    /// session here, as this Logbook does not have it or the file was relinked to another.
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

    /// Whether a session's file added now follows the Logbook's mapping. Not while something is set for this
    /// video: that is for every file of it, whoever made it and whether another file reads it, and a mapping
    /// somebody made is not dropped without asking. Following is offered then.
    public var newDataFollowsLogbook: Bool { settings.attributeMappings.isEmpty }

    /// Whether a session's file just entered is read with a mapping of this video's though it could follow the
    /// Logbook's: that is said, as nothing else would tell that the session's and its car's are not in force.
    public func passesOverLogbook(_ id: InputID, isArchive: Bool) -> Bool {
        guard let settings = input(id)?.dataSettings, settings.logbookEntryID != nil else { return false }
        return settings.canFollowMapping(isArchive: isArchive)
    }

    /// Whether a data file added a moment ago takes the Logbook's mapping. The driver may have mapped it meanwhile.
    public func takesMappingFromLogbook(_ id: InputID) -> Bool {
        guard let new = input(id)?.dataSettings else { return false }
        return newDataFollowsLogbook && new.logbookMapping == nil && !new.hasOwnMapping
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
    /// Relinked to another file than its session's, a data file follows the Logbook no more: that session's car
    /// says nothing of it. It keeps its copy, which stays all it is read with, and is no session's: as its own
    /// table the copy would have the video's and the one in Settings under it, which fill what it leaves open.
    public mutating func leaveMappedSession() {
        changeDataSettings { if $0.logbookMapping != nil { $0.logbookEntryID = nil } }
    }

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
