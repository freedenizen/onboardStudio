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
    /// The Logbook's session of each data file that is that session's own, by its place or its bytes.
    var sessionFiles: [InputID: UUID] = [:]
    /// The Logbook's session of each data file that could follow its mapping and does not.
    var offered: [InputID: UUID] = [:]
    /// Which files are a session's own though they are elsewhere.
    var contents = FileContents()
    /// The question which mapping to keep, while it is asked.
    var offer: MappingOffer?
    /// Files just added that could follow the Logbook's mapping and do not, to be said when the compile that
    /// entered them is done: what it binds has a line of its own.
    var passedOver = PassedOverFiles()
    /// What waits for the compile under way: offers taken up, and answers to their questions.
    var awaiting = AwaitedAnswers<MappingAnswer>()
    /// The file last chosen for a data file, while it is compared with the one it was.
    var relinks: [InputID: UUID] = [:]

    /// `rereadsAddedFile`, for the one compile it is about.
    mutating func takesReread() -> Bool {
        defer { rereadsAddedFile = false }
        return rereadsAddedFile
    }
}

// MARK: - Following the Logbook's attribute mapping and its processing

extension EditorModel {
    /// Takes the mapping in force in the Logbook for every data file that follows it, and how its session's data is
    /// worked on for every one that follows that (#935), before the files are read, so that a long log is not read once with each. Returns whether anything changed, which starts
    /// a compile of its own.
    ///
    /// As with the line-up (#930) it is no step of Undo, and when the project has the mapping already it
    /// changes nothing and the document stays clean.
    func followMappings() -> Bool {
        let settings = document.project.dataInputs.compactMap(\.dataSettings)
        guard settings.contains(where: { $0.followsLogbookMapping || $0.takesLogbookProcessing }),
            let mappings = LogbookGlance.shared.mappings
        else { return false }
        var changes: [MappingRefresh] = []
        var worked: [ProcessingRefresh] = []
        document.apply(nil, name: "Follow the Logbook's Mapping") { project in
            changes = project.followMappings { logbookEntry($0).map(mappings.inForce(for:)) }
            worked = project.followProcessing { logbookEntry($0).map(mappings.processing(for:)) }
        }
        guard !changes.isEmpty || !worked.isEmpty else { return false }
        // Files added since the last save have marked it already, and Undo of that is back to the file.
        let added = following.added.clips(saves: document.saves)
        if changes.marksEdited(added: added) || worked.marksEdited(added: added) { mapping.owesEditedMark = true }
        let roles = changes.reduce(into: Set<String>()) { $0.formUnion($1.roles) }
        let lines = [
            roles.isEmpty ? nil : MappingWording.followed(roles),
            worked.isEmpty ? nil : ProcessingWording.followed(worked),
        ].compactMap(\.self)
        if !lines.isEmpty { statusMessage = lines.joined(separator: " ") }
        syncFromDocument()
        return true
    }

    /// The Logbook's mappings changed, how its sessions are worked on, or its cars or sessions did: the files that
    /// follow take theirs, and a lap of another session is read again as it is there.
    func logbookMappingsChanged() {
        // A compile under way looks when it is done.
        if compileReads == nil { lookForMappingOffers() }
        guard let mappings = LogbookGlance.shared.mappings else { return }
        var now = project
        let isDue =
            !now.followMappings { logbookEntry($0).map(mappings.inForce(for:)) }.isEmpty
            || !now.followProcessing { logbookEntry($0).map(mappings.processing(for:)) }.isEmpty
        let readsLapsAnew = loaded?.hasLapsToReadAnew { logbookEntry($0).map(mappings.reading(for:)) } ?? false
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
        if let line = mapping.passedOver.line(
            after: statusMessage,
            isUnreadable: project.newDataFollowsLogbook && LogbookGlance.shared.mappings == nil)
        {
            statusMessage = line
        }
        takeAwaitedAnswers()
    }

    /// What the Logbook says of the video's files, for `LogbookFollower` to tell when it says another thing.
    var mappingsDue: MappingsDue {
        let mappings = LogbookGlance.shared.mappings
        let followers = project.mappingLevels { logbookEntry($0) != nil }.followers
        return MappingsDue(
            sessions: Set(
                project.dataInputs.compactMap(\.dataSettings?.settingsSessionID).filter { logbookEntry($0) != nil }),
            files: followers.compactMapValues { id in logbookEntry(id).flatMap { mappings?.inForce(for: $0) } },
            processing: Dictionary(
                project.dataInputs.compactMap { input in processingInForce(for: input).map { (input.id, $0) } }
            ) { first, _ in first },
            laps: Dictionary(
                (loaded?.logbookLapKeys ?? [:]).keys.compactMap { id in
                    logbookEntry(id).flatMap { mappings?.reading(for: $0).key }.map { (id, $0) }
                }
            ) { first, _ in first })
    }

    struct MappingsDue: Equatable {
        /// Those the Logbook has of the video's.
        let sessions: Set<UUID>
        let files: [InputID: AttributeMappingTable]
        /// How the sessions of the files that follow that are worked on.
        let processing: [InputID: DataProcessing]
        let laps: [UUID: String]
    }

    /// The copy a data file starts with that is the session `entry`; `nil` while the cars cannot be read. Such
    /// a file keeps its own chain, and following is offered.
    func mappingInForce(for entry: LogbookEntry) -> AttributeMappingTable? {
        LogbookGlance.shared.mappings?.inForce(for: entry)
    }

    /// Points a data file that is a session of the Logbook, or keeps a copy of its mapping, at `url`. What that file is
    /// says which session it is from here on (#993) and whether it follows that. Long logs may have to be read for it,
    /// so off the main thread and before anything changes.
    func relinkFollower(_ input: Input, to url: URL) {
        let session = input.dataSettings?.settingsSessionID
        let (known, old, choice) = (
            session.flatMap(logbookEntry).flatMap { record(of: input, on: $0) }, dataFileURL(of: input), UUID()
        )
        let (current, isOtherLogger) = (
            input.dataSettings?.logbookEntryID, input.dataSettings?.isOtherLogger == true
        )
        let logbook = AppLogbook.shared
        mapping.relinks[input.id] = choice
        statusMessage = "Comparing \(url.lastPathComponent) with the file it stands in for…"
        Task { [weak self] in
            let whose = await Task.detached(priority: .userInitiated) {
                // Another logger's file is no session of its own, and is told by its bytes alone.
                isOtherLogger
                    ? .same(FileContents.match(url, session: known, old: old))
                    : ProjectLogbook.session(ofRelinked: url, standingInFor: old, of: current, in: logbook)
            }.value
            guard let self, mapping.relinks[input.id] == choice else { return }
            mapping.relinks[input.id] = nil
            // Undone, removed or changed meanwhile, it is not the file the choice was made for.
            guard let now = project.input(input.id), now.source == input.source,
                now.dataSettings?.settingsSessionID == session
            else {
                statusMessage = "The data file was changed meanwhile, so it was not relinked. Choose Relink… again."
                return
            }
            let match = whose.match
            let entry = (whose.sessionID ?? session).flatMap(logbookEntry)
            let inForce = entry.flatMap(mappingInForce(for:))
            let processing = entry.flatMap(processingInForce(for:))
            var outcome = RelinkedMapping.unchanged
            var (stopsProcessing, stopsLineUp) = (false, false)
            let hadItsLaps = now.dataSettings?.followsLogbookLaps == true
            updateInput(input.id, name: "Relink Input") {
                $0.source = MediaReference.make(for: url, relativeTo: self.fileURL)
                outcome = $0.relinkMapping(match, inForce: inForce)
                stopsProcessing = $0.relinkProcessing(match, inForce: processing)
                stopsLineUp = $0.relinkLineUp(match)
                $0.relinkSession(whose, isTimed: entry?.saysWhatTimesIt == true)
            }
            let stopsLaps = hadItsLaps && project.input(input.id)?.dataSettings?.followsLogbookLaps != true
            let line = LapsFollowingWording.relinked(input.label, outcome, stopsLaps: stopsLaps)
            var words =
                stopsProcessing
                ? line.map { "\($0) \(ProcessingWording.stoppedToo)" } ?? ProcessingWording.stopped(input.label) : line
            if stopsLineUp {
                words =
                    words.map { "\($0) \(LoggerFollowingWording.stoppedToo)" }
                    ?? LoggerFollowingWording.stopped(input.label)
            }
            let goesWith = RelinkedSessionWording.relinked(input.label, whose, title: entry?.nameAndTime)
            words = [goesWith, words].compactMap(\.self).joined(separator: " ")
            statusMessage = words.flatMap { $0.isEmpty ? nil : $0 } ?? "Relinked to \(url.lastPathComponent)."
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
        if document.project.mappingResolver(for: now, allSessions: global).folded.readingKey != was
            || now.processing != before?.processing
        {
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
        guard let settings = project.input(id)?.dataSettings, settings.followsLogbookMapping else { return nil }
        return settings.settingsSessionID.flatMap(logbookEntry)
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
