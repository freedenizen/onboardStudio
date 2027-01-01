import AppKit
import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - Projects and the logbook (#349)

/// A data file added to the project, to be entered in the logbook once it has loaded.
struct PendingLogbookEntry {
    let id: InputID
    /// Whose the user said the file is, when they were asked (#841).
    let owner: ProjectLogbook.Owner?
    /// The file is a Logbook session's own, added from the Logbook (#869).
    let fromLogbook: Bool

    /// It goes to a session as another of its loggers, whose laps are not from it.
    var isKeptOnSession: Bool {
        switch owner {
        case .thisSession, .session: true
        case .newSession, nil: false
        }
    }
}

extension EditorModel {
    /// Called after every compile: a data file the user has just added is entered in the logbook
    /// (when the preference says so), the input remembers its entry, and blank details are filled
    /// from the entry's car and driver. **Only for a file just added**, as the track definition
    /// and the details are; opening a saved project changes nothing.
    ///
    /// Files are filed in the order they were added, so a file the user said is another logger of
    /// this session (#841) finds the session of the project's first data file already entered. A
    /// file still loading holds up those after it; one that cannot be read is not entered.
    func enterPendingInLogbook() {
        while let pending = pendingLogbook.first {
            let id = pending.id
            guard let input = project.input(id), problems[id] == nil else {
                pendingLogbook.removeFirst()
                continue
            }
            guard let session = sessions[id] else { return }
            pendingLogbook.removeFirst()
            guard UserDefaults.standard.value(for: Preferences.logbookAutoAdd), input.dataSettings != nil else {
                // It is a session all the same when the Logbook handed it over.
                notePassedOver(id)
                setUpLaps(of: id)
                continue
            }
            // The details it fills in are part of adding the file (#867).
            asPartOfAdding([id]) {
                enterInLogbook(input, session: session, as: pending.owner, fromLogbook: pending.fromLogbook)
            }
        }
    }

    /// `fromLogbook`: the file is a Logbook session's own, added from the Logbook (#869).
    private func enterInLogbook(
        _ input: Input, session: TelemetrySession, as owner: ProjectLogbook.Owner?, fromLogbook: Bool
    ) {
        guard let settings = input.dataSettings else { return }
        let id = input.id
        let url = dataFileURL(of: input)
        let logbook = AppLogbook.shared
        let model = LogbookModel.shared
        // The session a video was made from is this one, though its file has been written again since: looked
        // up by its bytes it was entered a second time, and the video's clips lost their session (#930).
        if fromLogbook, let entry = settings.logbookEntryID.flatMap({ logbook.entry(id: $0) }) {
            notePassedOver(id)
            setUpLaps(of: id)
            return fillDetails(fromEntry: entry)
        }
        // A file the user was asked about is one step of the Logbook window's Undo (#454): its
        // keeping on a session, or the session it became. Unasked, it is bookkeeping, as it was.
        let before = owner == nil ? nil : logbook.snapshot()
        do {
            var request = ProjectLogbook.Request(
                url: url, session: session, importerID: settings.importerID, circuitID: circuit(for: id)?.circuit.id,
                car: project.details.car, driver: project.details.driver, runLines: RunLines(settings))
            request.timed = laps.timed.removeValue(forKey: id)
            request.recorded = laps.recorded[id]
            let filing = try ProjectLogbook.file(
                request, as: owner, thisSession: owner == .thisSession ? thisSessionEntryID(excluding: id) : nil,
                into: logbook)
            let entry: LogbookEntry
            let name: String
            // Bookkeeping, not an edit the user made: no undo step of its own in the project.
            switch filing {
            case .entered(let enrolment):
                entry = enrolment.entry
                name = "Add Session"
                // Its session's mapping with it (#933), and how its data is worked on (#935), unless its columns may
                // have other names.
                let inForce = enrolment.isOtherExport ? nil : logbook.mappingsIfReadable()
                let mapping = project.takesMappingFromLogbook(id) ? inForce?.inForce(for: entry) : nil
                // And its laps (#934), as they are the session's own file's.
                let followsLaps = !enrolment.isOtherExport && !settings.hasOwnLaps
                // The glance may have read the Logbook before the session was in it.
                model.reload()
                link(
                    id,
                    to: .init(
                        entryID: entry.id, mapping: mapping, processing: inForce?.processing(for: entry),
                        followsLaps: followsLaps))
                if !enrolment.isOtherExport { notePassedOver(id) }
            case .joined(let session, _):
                entry = session
                name = LogbookEditName.addingFurtherFile(named: url.lastPathComponent)
                followSession(session, asOtherLogger: id)
            }
            let lapsLine = setUpLaps(of: id)
            let file = url.lastPathComponent
            if let line = filing.statusLine(of: file, fromLogbook: fromLogbook, title: Self.sessionTitle) {
                statusMessage = [line, lapsLine].compactMap(\.self).joined(separator: " ")
            }
            fillDetails(fromEntry: entry)
            if let before { model.record(name, since: before, undo: model.windowUndo) }
            // Just added to its session: read with it once it is lined up, which the match alone may do (#936). The
            // session says how it went, and the video follows it.
            if case .joined(let session, isNew: true) = filing, let file = session.furtherFile(for: url) {
                Task { await model.lineUpLogger(file.contentHash, of: session.id, undo: model.windowUndo) }
            }
        } catch {
            model.reload()
            setUpLaps(of: id)
            statusMessage =
                "Could not enter \(url.lastPathComponent) in the logbook: \(error.localizedDescription)"
        }
    }

    /// Another logger's file is read as its session is, and lined up as that has it: where this video puts it only when
    /// its driver has already put it somewhere (#936).
    private func followSession(_ session: LogbookEntry, asOtherLogger id: InputID) {
        // The glance may have read the Logbook before the file was with the session.
        LogbookModel.shared.reload()
        let mappings = AppLogbook.shared.mappingsIfReadable()
        let link = DataEnrolments.Link(
            joinedEntryID: session.id,
            mapping: project.takesMappingFromLogbook(id) ? mappings?.inForce(for: session) : nil,
            processing: mappings?.processing(for: session),
            followsLineUp: !(project.input(id).map(following.byHand.moved) ?? false))
        self.link(id, to: link)
        notePassedOver(id)
    }

    /// The logbook session of the project's first data file: what *This Session* means in the
    /// question whose a file is (#841), by the rule the question itself follows.
    func thisSessionEntryID(excluding id: InputID? = nil) -> UUID? {
        guard let first = project.dataInputs.first(where: { $0.id != id }) else { return nil }
        return ProjectLogbook.sessionOfFirstFile(
            entryID: first.dataSettings?.logbookEntryID, joinedTo: first.dataSettings?.joinedLogbookEntryID,
            at: dataFileURL(of: first), logbook: AppLogbook.shared)?.id
    }

    /// Called after every compile: a start and a finish of runs that changed here are kept on the session, for a file
    /// with laps of its own. One that has them from the Logbook is another matter (`keepRunsInLogbook`).
    func syncRunsToLogbook() {
        guard let loaded,
            ProjectLogbook.keepRuns(
                of: project, read: loaded, recorded: laps.recorded, agreed: &laps.runs, in: AppLogbook.shared,
                tracks: trackLibrary)
        else { return }
        LogbookModel.shared.reload()
    }

    /// The car and the driver the logbook already knows, into blank details.
    func fillDetails(fromEntry entry: LogbookEntry) {
        var suggested = ProjectDetails()
        suggested.car = entry.car
        suggested.driver = entry.driver
        let (details, filled) = project.details.fillingBlanks(from: suggested)
        guard !filled.isEmpty else { return }
        edit("Fill In Video Details") { $0.details = details }
    }

    /// Where a data input's file is: the compiler's answer when it has one, else the reference
    /// resolved against the project's folder.
    func dataFileURL(of input: Input) -> URL {
        loaded?.mediaURLs[input.id] ?? input.source.resolved(relativeTo: location.baseDirectory)
    }

    /// Whether Coaching, opened on this project, would read the logbook session `entry` (#462):
    /// the data file it reads is that session's. A project that only has the session among other
    /// data files, and reads another, is not the session's project; nor is one relinked to another file.
    func coaches(_ entry: LogbookEntry) -> Bool {
        guard let input = ProjectCoachingSource(editor: self).input, input.dataSettings?.mappingDetached != true else {
            return false
        }
        return entry.isSession(of: input, at: dataFileURL(of: input))
    }

    /// Every entry this project's data inputs came from.
    var logbookEntryIDs: [UUID] { project.dataInputs.compactMap { $0.dataSettings?.logbookEntryID } }

    /// Where the project is saved now, as its document has it. `fileURL` is where the window was
    /// opened from, so it stays `nil` for a project that was new and has been saved since (#667).
    var savedURL: URL? {
        window.flatMap { NSDocumentController.shared.document(for: $0) }?.fileURL ?? fileURL
    }

    /// The saved project on each of its entries, once it has a place on disk.
    ///
    /// Called after every compile and when the project is saved (#667). It used to be called
    /// only as a data file was entered, with the place the window was opened from: a project made
    /// from a session is new then and has no place, so saving it afterwards listed it on no
    /// session, and the Logbook's Getting Started never ticked its video.
    ///
    /// A session whose data it no longer has lists it no more (#1096), once what is saved has none of it either: closed
    /// without saving, it is that session's video still.
    func recordProjectInLogbook() {
        guard let url = savedURL else { return }
        let ids = logbookEntryIDs
        if !ids.isEmpty, ProjectLogbook.record(project: url, in: ids, logbook: AppLogbook.shared) {
            LogbookModel.shared.reload()
        }
        let sessions = project.dataSessionIDs
        let now = ListedVideo(
            url: url, sessions: sessions, saved: FileContents.Stamp(of: ProjectLocation(url).jsonURL))
        guard now != listed else { return }
        listed = now
        // Asked again once the files have been read, as an Undo may have given it its data back.
        listing = Self.takeOffSessions(url, but: sessions) { [weak self] in self?.project.dataSessionIDs ?? sessions }
    }

    /// The window has closed, which it does only once what was to be saved is: what is saved at `url` says alone which
    /// sessions list the video now. With another window on it, as one brought back after a crash (#825), that one says.
    @discardableResult
    static func closed(_ url: URL?) -> Task<Void, Never>? {
        guard let url else { return nil }
        return takeOffSessions(url, but: []) {
            let isOpen = NSDocumentController.shared.documents.contains { document in
                document.fileURL.map { OneWindowAfterACrash.sameFile($0, url) } ?? false
            }
            return isOpen ? nil : []
        }
    }

    /// `open` gives the sessions of the video as it is open once the files have been read, or `nil` to leave it listed.
    private static func takeOffSessions(
        _ url: URL, but sessions: Set<UUID>, open: @escaping @MainActor () -> Set<UUID>?
    ) -> Task<Void, Never> {
        let logbook = AppLogbook.shared
        return Task {
            let found = await Task.detached(priority: .utility) {
                ProjectLogbook.entries(listing: url, without: sessions, logbook: logbook)
            }.value
            guard !found.isEmpty, let open = open() else { return }
            let left = found.filter { !open.contains($0) }
            if ProjectLogbook.remove(project: url, from: left, logbook: logbook) { LogbookModel.shared.reload() }
        }
    }

    /// What decides which sessions list a video: looked at again when one of these is another, not at every compile, as
    /// it reads the whole Logbook.
    struct ListedVideo: Equatable {
        let url: URL
        let sessions: Set<UUID>
        /// Its file as it was then: a save under way, or a drive plugged in again, makes it another.
        let saved: FileContents.Stamp?
    }

    /// An export on each entry, when it finishes.
    func recordExportInLogbook(_ url: URL) {
        guard !logbookEntryIDs.isEmpty else { return }
        ProjectLogbook.record(export: url, in: logbookEntryIDs, logbook: AppLogbook.shared)
        LogbookModel.shared.reload()
    }

    /// A data file that moved: the project's path no longer resolves but the entry's bookmark
    /// does, so the input takes the new place (undoable, and it compiles again); or the entry's
    /// path is stale while the project's is good, so the entry learns it. Once per load.
    func relinkThroughLogbook() {
        guard !relinkedThroughLogbook, loaded != nil else { return }
        relinkedThroughLogbook = true
        let logbook = AppLogbook.shared
        for input in project.dataInputs {
            if let joined = input.dataSettings?.joinedLogbookEntryID {
                relinkThroughLogbook(input, keptOn: joined, logbook: logbook)
                continue
            }
            guard let entryID = input.dataSettings?.logbookEntryID else { continue }
            if problems[input.id] != nil,
                let url = ProjectLogbook.relinkedURL(for: entryID, of: input, logbook: logbook),
                url != dataFileURL(of: input)
            {
                let base = fileURL
                updateInput(input.id, name: "Relink Data File") {
                    $0.source = MediaReference.make(for: url, relativeTo: base)
                }
                statusMessage = "Found \(url.lastPathComponent) where the logbook last saw it."
            } else if problems[input.id] == nil {
                ProjectLogbook.relink(entryID: entryID, to: dataFileURL(of: input), logbook: logbook)
            }
        }
    }

    /// The same, for a file kept on a session as another of its loggers (#841).
    private func relinkThroughLogbook(_ input: Input, keptOn entryID: UUID, logbook: Logbook) {
        let own = dataFileURL(of: input)
        if problems[input.id] != nil, input.dataSettings?.isRelinkedToAnother != true,
            let url = ProjectLogbook.relinkedFurtherURL(for: entryID, at: own, logbook: logbook), url != own
        {
            let base = fileURL
            updateInput(input.id, name: "Relink Data File") {
                $0.source = MediaReference.make(for: url, relativeTo: base)
            }
            statusMessage = "Found \(url.lastPathComponent) where the logbook last saw it."
        } else if problems[input.id] == nil {
            ProjectLogbook.relinkFurtherFile(of: entryID, to: own, logbook: logbook)
        }
    }
}
