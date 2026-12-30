import Foundation

/// What a window remembers of the clips added since it opened, while the Logbook is asked for their place
/// (#930). None of it is in the file.

/// Clips whose place is still to be taken from the Logbook as part of adding them: laid out, a second camera
/// in a corner. That ends when the document is saved. The driver has seen the video as it was saved, and
/// what moves in it from then on is a change to it like any other.
public struct ClipArrivals: Equatable, Sendable {
    private var added: [InputID: Int] = [:]

    public init() {}

    /// `saves`: how often the document had been saved when the clips were added.
    public mutating func add(_ clips: some Sequence<InputID>, saves: Int) {
        for id in clips { added[id] = saves }
    }

    public mutating func remove(_ clips: some Sequence<InputID>) {
        for id in clips { added[id] = nil }
    }

    /// Those added since the last save.
    public func clips(saves: Int) -> Set<InputID> { Set(added.filter { $0.value == saves }.keys) }
}

/// Clips entered in the Logbook some time after they were added. It is no step of Undo, so a step taken in
/// between restores a project from before it: the clip is there, its link is not. It is put back, as the
/// Undo was of something else.
public struct ClipEnrolments: Equatable, Sendable {
    private struct Enrolment: Equatable, Sendable {
        let link: LogbookClipLink
        let source: MediaReference
        let moment: Int
    }
    private var clips: [InputID: Enrolment] = [:]

    public init() {}

    /// `moment` counts the document's changes and enrolments, one after the other.
    public mutating func record(_ links: [InputID: LogbookClipLink], in project: Project, at moment: Int) {
        for (id, link) in links {
            guard let source = project.input(id)?.source else { continue }
            clips[id] = Enrolment(link: link, source: source, moment: moment)
        }
    }

    /// The project a step kept at `moment`, with the clips entered since then following, and which those are.
    /// One kept after a clip was entered is as it was: a clip without a link there had stopped following.
    public func restoring(_ kept: Project, from moment: Int) -> (project: Project, relinked: Set<InputID>) {
        let links = clips.filter { id, clip in
            guard clip.moment > moment, let input = kept.input(id) else { return false }
            return input.logbookClip == nil && input.source == clip.source
        }
        var project = kept
        project.link(links.mapValues(\.link))
        return (project, Set(links.keys))
    }
}

/// Data files entered in the Logbook once they had been read, some time after they were added (#933): the
/// same as `ClipEnrolments`, for the session a file is and its copy of that session's attribute mapping.
public struct DataEnrolments: Equatable, Sendable {
    /// What entering a file in the Logbook gave it.
    public struct Link: Equatable, Sendable {
        /// The session the file is, or the one it was kept with as another of its loggers.
        public var entryID: UUID?
        public var joinedEntryID: UUID?
        public var mapping: AttributeMappingTable?
        /// How the session's data is worked on, for a file that follows that (#935).
        public var processing: DataProcessing?
        /// It has its laps from the session (#934).
        public var followsLaps: Bool
        /// Another logger's file, which lies beside the session's own as the Logbook has it (#936).
        public var followsLineUp: Bool

        public init(
            entryID: UUID? = nil, joinedEntryID: UUID? = nil, mapping: AttributeMappingTable? = nil,
            processing: DataProcessing? = nil, followsLaps: Bool = false, followsLineUp: Bool = false
        ) {
            self.processing = processing
            self.followsLaps = followsLaps
            self.followsLineUp = followsLineUp
            self.entryID = entryID
            self.joinedEntryID = joinedEntryID
            self.mapping = mapping
        }
    }
    private struct Enrolment: Equatable, Sendable {
        let link: Link
        let source: MediaReference
        let moment: Int
    }
    private var files: [InputID: Enrolment] = [:]

    public init() {}

    public mutating func record(_ link: Link, of id: InputID, in project: Project, at moment: Int) {
        guard let source = project.input(id)?.source else { return }
        files[id] = Enrolment(link: link, source: source, moment: moment)
    }

    /// The project a step kept at `moment`, with the files entered since then linked again.
    public func restoring(_ kept: Project, from moment: Int) -> Project {
        var project = kept
        for (id, file) in files where file.moment > moment {
            guard let input = kept.input(id), input.source == file.source, let settings = input.dataSettings,
                settings.logbookEntryID == nil, settings.joinedLogbookEntryID == nil
            else { continue }
            project.link(id, to: file.link)
        }
        return project
    }
}

extension Project {
    /// Notes on a data file what entering it in the Logbook gave it.
    public mutating func link(_ id: InputID, to link: DataEnrolments.Link) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        let newDataFollowsLogbook = newDataFollowsLogbook
        inputs[index].changeDataSettings {
            if let entry = link.entryID { $0.logbookEntryID = entry }
            if let joined = link.joinedEntryID { $0.joinedLogbookEntryID = joined }
            if link.followsLaps { $0.followsLogbookLaps = true }
            if link.followsLineUp { $0.followsLogbookLineUp = true }
            // Set by the driver meanwhile, it is the video's.
            if let processing = link.processing, !$0.hasOwnProcessing { $0.followProcessing(processing) }
            // Mapped by the driver meanwhile, it keeps that.
            if let mapping = link.mapping, newDataFollowsLogbook, !$0.hasOwnMapping { $0.logbookMapping = mapping }
        }
    }
}

/// Whether the driver lined a data file up while the Logbook was being asked for the place of a clip just
/// added: the clip then leaves it there. What the app does by itself, such as lining a new file up by the
/// clocks, is not the driver's.
public struct HandLineUps: Equatable, Sendable {
    private var known: [InputID: SyncSettings] = [:]

    public init() {}

    /// A clip or a data file was added: the data is watched from here on, if it is not already.
    public mutating func watch(_ project: Project) {
        for data in project.dataInputs where known[data.id] == nil { known[data.id] = data.sync }
    }

    /// The app itself put the data at `sync`.
    public mutating func appPlaced(_ data: InputID, at sync: SyncSettings) {
        if known[data] != nil { known[data] = sync }
    }

    /// Whether the driver has moved this file since.
    public func moved(_ data: Input) -> Bool { known[data.id].map { $0 != data.sync } ?? false }

    /// Whether the driver has moved the session's data since.
    public func moved(_ sessionID: UUID, in project: Project) -> Bool {
        project.dataInputs.contains { data in
            guard data.dataSettings?.logbookEntryID == sessionID, let was = known[data.id] else { return false }
            return was != data.sync
        }
    }
}
