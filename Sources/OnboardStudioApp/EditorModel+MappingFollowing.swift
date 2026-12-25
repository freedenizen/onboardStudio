import AppKit
import MediaKit
import ProjectModel
import TelemetryKit

/// What the editor knows of the Logbook's attribute mapping of its data files (#933). The copies are in the
/// file; none of this is.
struct MappingFollowingState {
    /// A copy was replaced and the document is not marked edited yet: it is once a compile is done, as the
    /// window may not be there before.
    var owesEditedMark = false
    /// A file just added has taken a mapping it was not read with: what binds to it when it is read again is
    /// still part of adding it.
    var rereadsAddedFile = false
    /// The Logbook's session of each data file that could follow its mapping and does not.
    var offered: [InputID: UUID] = [:]
    /// Which files are a session's own though they are elsewhere.
    var contents = FileContents()
    /// The question which mapping to keep, while it is asked.
    var offer: MappingOffer?
    /// Files just added that could follow the Logbook's mapping and do not, to be said when the compile that
    /// entered them is done: what it binds has a line of its own.
    var passedOver: [String] = []
    /// What waits for the compile under way: an offer taken up, or its answer. The last one asked for.
    var awaitingCompile: (@MainActor () -> Void)?
    /// The file last chosen for a data file, while it is compared with the one it was.
    var relinks: [InputID: UUID] = [:]

    /// `rereadsAddedFile`, for the one compile it is about.
    mutating func takesReread() -> Bool {
        defer { rereadsAddedFile = false }
        return rereadsAddedFile
    }
}

// MARK: - Following the Logbook's attribute mapping

extension EditorModel {
    /// Takes the mapping in force in the Logbook for every data file that follows it, before the files are
    /// read, so that a long log is not read once with each. Returns whether anything changed, which starts
    /// a compile of its own.
    ///
    /// As with the line-up (#930) it is no step of Undo, and when the project has the mapping already it
    /// changes nothing and the document stays clean.
    func followMappings() -> Bool {
        guard document.project.dataInputs.contains(where: { $0.dataSettings?.logbookMapping != nil }),
            let mappings = LogbookGlance.shared.mappings
        else { return false }
        var changes: [MappingRefresh] = []
        document.apply(nil, name: "Follow the Logbook's Mapping") { project in
            changes = project.followMappings { logbookEntry($0).map(mappings.inForce(for:)) }
        }
        guard !changes.isEmpty else { return false }
        // Files added since the last save have marked it already, and Undo of that is back to the file.
        if changes.marksEdited(added: following.added.clips(saves: document.saves)) { mapping.owesEditedMark = true }
        let roles = changes.reduce(into: Set<String>()) { $0.formUnion($1.roles) }
        if !roles.isEmpty { statusMessage = MappingWording.followed(roles) }
        syncFromDocument()
        return true
    }

    /// The Logbook's mappings changed, or its cars or sessions did: the files that follow take theirs, and a
    /// lap of another session is read again through its own.
    func logbookMappingsChanged() {
        // A compile under way looks when it is done.
        if compileReads == nil { lookForMappingOffers() }
        guard let mappings = LogbookGlance.shared.mappings else { return }
        let isDue = project.mappingLevels { logbookEntry($0) != nil }.followers.contains { input, session in
            logbookEntry(session).map(mappings.inForce(for:)) != project.input(input)?.dataSettings?.logbookMapping
        }
        let readsLapsAnew = (loaded?.logbookLapKeys ?? [:]).contains { session, key in
            logbookEntry(session).map { mappings.inForce(for: $0).readingKey != key } ?? false
        }
        if isDue || readsLapsAnew { scheduleCompile() }
    }

    /// Called after every compile: the window is there by now to be marked.
    func markMappingsFollowed() {
        guard mapping.owesEditedMark, window != nil else { return }
        mapping.owesEditedMark = false
        markEdited()
    }

    /// Called after every compile, once the next one it owes has begun.
    func finishMappingCompile() {
        if !mapping.passedOver.isEmpty {
            let line = MappingWording.passesOver(
                mapping.passedOver, isUnreadable: project.newDataFollowsLogbook && LogbookGlance.shared.mappings == nil)
            mapping.passedOver = []
            statusMessage = [statusMessage, line].compactMap(\.self).joined(separator: " ")
        }
        guard compileReads == nil, let act = mapping.awaitingCompile else { return }
        mapping.awaitingCompile = nil
        if statusMessage == MappingWording.askedSoon { statusMessage = nil }
        act()
    }

    /// Runs `act` with the video read as it is now: at once, or when the compile under way is done, as until
    /// then `loaded` is of the video before the last edit.
    func onceCompiled(_ act: @escaping @MainActor () -> Void) {
        guard compileReads != nil else { return act() }
        mapping.awaitingCompile = act
        statusMessage = MappingWording.askedSoon
    }

    /// What the Logbook says of the video's files, for `LogbookFollower` to tell when it says another thing.
    var mappingsDue: MappingsDue {
        let mappings = LogbookGlance.shared.mappings
        let followers = project.mappingLevels { logbookEntry($0) != nil }.followers
        return MappingsDue(
            sessions: Set(logbookEntryIDs.filter { logbookEntry($0) != nil }),
            files: followers.compactMapValues { id in logbookEntry(id).flatMap { mappings?.inForce(for: $0) } },
            laps: Dictionary(
                (loaded?.logbookLapKeys ?? [:]).keys.compactMap { id in
                    logbookEntry(id).flatMap { mappings?.inForce(for: $0).readingKey }.map { (id, $0) }
                }
            ) { first, _ in first })
    }

    struct MappingsDue: Equatable {
        /// Those the Logbook has of the video's.
        let sessions: Set<UUID>
        let files: [InputID: AttributeMappingTable]
        let laps: [UUID: String]
    }

    /// The copy a data file starts with that is the session `entry`; `nil` while the cars cannot be read. Such
    /// a file keeps its own chain, and following is offered.
    func mappingInForce(for entry: LogbookEntry) -> AttributeMappingTable? {
        LogbookGlance.shared.mappings?.inForce(for: entry)
    }

    /// Points a data file that follows a session at `url`, and has it follow no more when that is another file.
    /// Both may be long logs, so they are compared off the main thread before anything changes.
    func relinkFollower(_ input: Input, to url: URL) {
        let session = input.dataSettings?.logbookEntryID
        let (known, old, choice) = (session.flatMap(logbookEntry)?.file, dataFileURL(of: input), UUID())
        mapping.relinks[input.id] = choice
        statusMessage = "Comparing \(url.lastPathComponent) with the file it stands in for…"
        Task { [weak self] in
            let isSame = await Task.detached(priority: .userInitiated) {
                FileContents.isSame(url, session: known, old: old)
            }.value
            guard let self, mapping.relinks[input.id] == choice else { return }
            mapping.relinks[input.id] = nil
            // Undone, removed or changed meanwhile, it is not the file the choice was made for.
            guard let now = project.input(input.id), now.source == input.source,
                now.dataSettings?.logbookEntryID == session
            else {
                statusMessage = "The data file was changed meanwhile, so it was not relinked. Choose Relink… again."
                return
            }
            updateInput(input.id, name: "Relink Input") {
                $0.source = MediaReference.make(for: url, relativeTo: self.fileURL)
                if !isSame { $0.leaveMappedSession() }
            }
            statusMessage =
                isSame ? "Relinked to \(url.lastPathComponent)." : MappingWording.stoppedFollowing(input.label)
        }
    }

    /// Enters in the project what the Logbook made of a data file just added: the session it is, or was kept
    /// with, and the session's mapping when the file follows it. Part of adding it, with no step of Undo.
    func link(_ id: InputID, to link: DataEnrolments.Link) {
        let before = project.input(id)?.dataSettings
        document.enrol(id, link)
        guard let now = document.project.input(id)?.dataSettings, now != before else { return }
        let global = AttributeMappingTable.inSettings()
        let was = before.map { project.mappingResolver(for: $0, allSessions: global).folded.readingKey }
        if document.project.mappingResolver(for: now, allSessions: global).folded.readingKey != was {
            mapping.rereadsAddedFile = true
        }
        syncFromDocument()
        // Saved since it was added, the file does not have the link.
        if !following.added.clips(saves: document.saves).contains(id) { markEdited() }
    }
}

// MARK: - Where a file's attributes are mapped

extension EditorModel {
    var mappingLevels: VideoMappingLevels { project.mappingLevels { logbookEntry($0) != nil } }

    /// The session whose mapping a data file follows, when the Logbook has it.
    func mappingSession(of id: InputID) -> LogbookEntry? {
        guard let settings = project.input(id)?.dataSettings, settings.logbookMapping != nil else { return nil }
        return settings.logbookEntryID.flatMap(logbookEntry)
    }

    /// The followed data file that a level of the Logbook is about, for what the video's gauges wait for: the
    /// session's own file, one of a session in the car, or any of them for all sessions.
    func follower(of subject: AttributeSubject?, at scope: AttributeMappingScope) -> InputID? {
        let candidates = project.dataInputs.map(\.id).filter { id in
            guard let session = mappingSession(of: id) else { return false }
            if scope == .global { return true }
            if scope == .session { return session.id == subject?.sessionID }
            return subject?.car.map { Garage.same($0, session.car) } ?? false
        }
        // The session the window was opened on, and then the one with something to do.
        return candidates.first { mappingSession(of: $0)?.id == subject?.sessionID }
            ?? candidates.first { !channelsWaitingForData(input: $0).isEmpty } ?? candidates.first
    }
}
