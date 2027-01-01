import AppKit
import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

/// What the editor knows of the Logbook's line-up of its clips (#930): nothing of it is in the file.
struct FollowingState {
    /// What the Logbook said of each session followed, when it was last asked.
    var sessions: [UUID: LogbookFollowing] = [:]
    /// The Logbook's clip and session of each clip that does not follow, for the offer to.
    var offered: [InputID: LogbookClipLink] = [:]
    /// Clips whose place is still to be taken from the Logbook as part of adding them.
    var arriving = ClipArrivals()
    /// What was left out of the session's clips, until the new video's first compile has said so (#1089).
    var leftOut: String?
    /// Every clip added since the window opened, by how often the document had been saved then.
    var added = ClipArrivals()
    /// Whether the driver lines the data up while the Logbook is asked for a clip's place.
    var byHand = HandLineUps()
    /// Data files added since the window opened (`Project.clipsHolding`).
    var addedData: Set<InputID> = []
    /// Clips the driver added by hand, whose session the Logbook is still to be asked for.
    var unasked: [InputID] = []
    /// Clips being looked at against the project's sessions.
    var asking: Set<InputID> = []
    /// The last match of a clip's sound and movement against a data file, which need not be made twice.
    var matched: Matched?
    /// Sessions whose file is being read, and those whose file could not be.
    var reading: Set<UUID> = []
    var unreadable: Set<UUID> = []
    /// Whether a data file is the one the Logbook has the session from, by both their paths.
    var sameFiles: [[String]: Bool] = [:]
    /// Fingerprints of the clips' files by path; a file that cannot be read has an empty one.
    var fingerprints: [String: String] = [:]
    /// Clips the status line has said are not lined up yet.
    var saidNotLinedUp: Set<UUID> = []
    /// The question whether to keep the video's line-up or take the Logbook's, while it is asked.
    var offer: FollowOffer?

    struct Matched {
        let data: InputID
        let clip: InputID
        /// `nil` when nothing in the clip matched.
        let place: ClipPlacing.Place?
    }
}

// MARK: - Following the Logbook's line-up

extension EditorModel {
    /// How long each clip's recording runs, as far as the files have been read.
    var clipLengths: [InputID: Double] {
        guard let media = loaded?.mediaInfo else { return [:] }
        return media.filter(\.value.hasVideo).mapValues(\.duration)
    }

    /// The clips that move on the timeline when `id` does: itself, and the rest of its session.
    func inputsMoving(with id: InputID) -> Set<InputID> {
        guard let session = project.input(id)?.logbookClip?.sessionID else { return [id] }
        return Set(project.clips(following: session).map(\.id))
    }

    /// The earliest a clip may be put on the timeline by hand.
    func leastOffset(of id: InputID) -> Double {
        guard let session = project.input(id)?.logbookClip?.sessionID else { return 0 }
        return project.leastOffset(ofClip: id, lineUps: project.lineUps(ofSession: session))
    }

    /// Takes the Logbook's line-up of every session the video follows. Called after every compile, which
    /// covers opening a project and every Undo, and when the Logbook changes. When the project has the
    /// line-up already it changes nothing, and the document stays clean.
    ///
    /// It is no step of Undo: the line-up is the Logbook's, whose own Undo takes it back. For clips just
    /// added it is part of adding them.
    func followLogbook() {
        guard loaded != nil else { return }
        following.arriving.add(document.relinked, saves: document.saves)
        document.relinked = []
        lookForClipsInLogbook()
        let followed = project.followedSessions
        following.sessions = following.sessions.filter { followed.contains($0.key) }
        for sessionID in followed { follow(sessionID) }
        followLoggers()
    }

    /// The Logbook changed: a clip was lined up, given to another session, taken out, or read again.
    func logbookChanged() {
        following.unreadable = []
        following.sameFiles = [:]
        // A compile under way follows when it is done, with every file's length known.
        guard compileReads == nil else { return }
        followLogbook()
    }

    private func follow(_ sessionID: UUID) {
        let clips = project.clips(following: sessionID)
        let links = clips.compactMap { $0.logbookClip?.clipID }
        guard let entry = logbookEntry(sessionID) else {
            following.sessions[sessionID] = LogbookFollowing(
                standings: Dictionary(links.map { ($0, .notInLogbook) }) { first, _ in first })
            return
        }
        guard let read = reading(links, of: entry) else { return }
        let before = following.sessions[sessionID]
        following.sessions[sessionID] = read
        take(read, ofSession: sessionID, clips: clips, previously: before)
        guard read.standings.values.contains(.notLinedUp), LogbookModel.shared.hasLoaded else { return }
        ClipLineUps.shared.lineUpIfNeeded(entry, session: LogbookModel.shared.sessions[sessionID])
        sayNotLinedUp(read, clips: clips)
    }

    private func take(
        _ read: LogbookFollowing, ofSession sessionID: UUID, clips: [Input], previously: LogbookFollowing?
    ) {
        let lineUps = read.lineUps
        let lengths = clipLengths
        let arriving = following.arriving.clips(saves: document.saves).intersection(clips.map(\.id))
        var changes: [LineUpChange] = []
        let before = project
        document.apply(nil, name: "Follow the Logbook's Line-Up") { project in
            changes =
                arriving.isEmpty
                ? project.follow(sessionID, lineUps: lineUps, lengths: lengths)
                : project.layOut(arriving, of: sessionID, lineUps: lineUps, lengths: lengths)
        }
        let placed = clips.filter {
            arriving.contains($0.id) && $0.logbookClip.map { lineUps[$0.clipID] != nil } == true
        }
        following.arriving.remove(placed.map(\.id))
        if document.project != before {
            syncFromDocument()
            // Clips added since the last save have marked it already, and Undo of that is back to the file.
            if arriving.isEmpty { markEdited() }
        }
        if !placed.isEmpty {
            noteStep(arrived(placed, read))
        } else if !changes.isEmpty {
            // A clip that was lined up with nothing has not moved, by hours, to its place: it has arrived.
            let range = logbookEntry(sessionID).flatMap(countedSession)?.timeRange
            let come = changes.filter { change in
                guard let link = clips.first(where: { $0.id == change.input })?.logbookClip else { return false }
                if previously?.standings[link.clipID] == .notLinedUp { return true }
                guard let range, let new = lineUps[link.clipID] else { return false }
                return !LogbookFollowing.runs(
                    from: new - change.seconds, for: lengths[change.input] ?? 0, during: range)
            }
            let moved = FollowingWording.moves(changes.filter { !come.contains($0) }, in: project)
            statusMessage =
                moved.isEmpty
                ? arrived(clips.filter { clip in come.contains { $0.input == clip.id } }, read)
                : FollowingWording.moved(moved)
        }
    }

    private func arrived(_ clips: [Input], _ read: LogbookFollowing) -> String {
        FollowingWording.arrived(
            clips.compactMap { clip in
                guard case .linedUp(_, let how)? = clip.logbookClip.flatMap({ read.standings[$0.clipID] })
                else { return nil }
                return (clip.label, how)
            })
    }

    /// Says once of each clip that nothing lines up yet that it is so, once the Logbook has tried.
    private func sayNotLinedUp(_ read: LogbookFollowing, clips: [Input]) {
        for clip in clips {
            guard let id = clip.logbookClip?.clipID, read.standings[id] == .notLinedUp,
                !following.saidNotLinedUp.contains(id)
            else { continue }
            if case .working? = ClipLineUps.shared.states[id]?.state {
                if following.arriving.clips(saves: document.saves).contains(clip.id) {
                    statusMessage = FollowingWording.liningUp(clip.label)
                }
                continue
            }
            following.saidNotLinedUp.insert(id)
            statusMessage = FollowingWording.notLinedUp(clip.label)
        }
    }

    /// The project changed with no step of Undo to say so: its document is marked edited, so that closing
    /// the window asks to save it.
    func markEdited() {
        window.flatMap { NSDocumentController.shared.document(for: $0) }?.updateChangeCount(.changeDone)
    }
}

// MARK: - What the Logbook has

extension EditorModel {
    var logbookDays: [TrackDay] { LogbookGlance.shared.days }
    func logbookEntry(_ id: UUID) -> LogbookEntry? { LogbookGlance.shared.entry(id) }

    /// Where the Logbook has the session at each of the clips `links`. `nil` when the session's file is
    /// still being read — it follows when it is — or cannot be, and the video keeps what it has.
    func reading(_ links: [UUID], of entry: LogbookEntry) -> LogbookFollowing? {
        let data = project.dataInputs.first { $0.dataSettings?.logbookEntryID == entry.id }
        let own = data.flatMap { sessions[$0.id] }
        // The project's data has not been read yet, or cannot be: what it counts in is not known.
        if data != nil, own == nil { return nil }
        guard let session = countedSession(of: entry) else { return nil }
        let records = logbookDays.flatMap(\.clips).filter { links.contains($0.id) }
        return LogbookFollowing(
            links: links, records: records, entry: entry, session: session,
            projectData: data.map { isFile(of: entry, $0) } == false ? own : nil)
    }

    /// Whether the data input is the very file the Logbook has the session from. Asked after every compile, so
    /// a file that is not where the Logbook last had it is looked for once, and nothing is mounted for it.
    func isFile(of entry: LogbookEntry, _ data: Input) -> Bool { isFile(entry.file, data) }

    /// The same of any record the Logbook has of a file.
    func isFile(_ known: LogbookEntry.SourceFile, _ data: Input) -> Bool {
        let own = dataFileURL(of: data).standardizedFileURL.path
        if URL(fileURLWithPath: known.path).standardizedFileURL.path == own { return true }
        if let answer = following.sameFiles[[known.path, own]] { return answer }
        let isSame = known.resolve(mounting: false)?.standardizedFileURL.path == own
        following.sameFiles[[known.path, own]] = isSame
        return isSame
    }

    /// The entry's session in the seconds its line-ups are in: as the project has read it already, when it
    /// has the same file whole, else as the Logbook reads it.
    func countedSession(of entry: LogbookEntry) -> TelemetrySession? {
        // A trimmed file ends early, and the clocks ask whether the clip ran while it did.
        let same = project.dataInputs.first {
            $0.dataSettings?.logbookEntryID == entry.id && $0.dataSettings?.trim == TrimRange.none
                && isFile(of: entry, $0)
        }
        return same.flatMap { sessions[$0.id] } ?? logbookSession(of: entry)
    }

    /// The entry's session as the Logbook reads it. `nil` while it is being read, after which the project
    /// follows, and when it cannot be.
    func logbookSession(of entry: LogbookEntry) -> TelemetrySession? {
        if let read = LogbookModel.shared.sessions[entry.id] { return read }
        guard !following.unreadable.contains(entry.id), !following.reading.contains(entry.id) else { return nil }
        // On a disk or server that is not connected: the driver opened a video, and did not ask for that.
        guard entry.resolveFile(mounting: false) != nil else {
            following.unreadable.insert(entry.id)
            return nil
        }
        following.reading.insert(entry.id)
        Task {
            let read = await LogbookModel.shared.session(for: entry)
            following.reading.remove(entry.id)
            if read == nil { following.unreadable.insert(entry.id) }
            guard compileReads == nil else { return }
            if read != nil { followLogbook() }
            askForClips()
        }
        return nil
    }

    /// Which clips that do not follow are clips of the Logbook's with a session, by their file: by its path
    /// at once, and by its fingerprint once that has been read, in the background.
    private func lookForClipsInLogbook() {
        let clips = project.videoInputs.filter { $0.logbookClip == nil }
        guard !clips.isEmpty else {
            following.offered = [:]
            return
        }
        let recorded = logbookDays.flatMap(\.clips).filter { $0.sessionID != nil }
        var found: [InputID: LogbookClipLink] = [:]
        var unread: [String] = []
        for clip in clips {
            let path = (loaded?.mediaURLs[clip.id] ?? location.resolve(clip.source)).standardizedFileURL.path
            let print = following.fingerprints[path]
            if let match = recorded.first(where: { $0.path == path })
                ?? recorded.first(where: { print?.isEmpty == false && $0.fingerprint == print }),
                let session = match.sessionID
            {
                found[clip.id] = LogbookClipLink(clipID: match.id, sessionID: session)
            } else if print == nil {
                unread.append(path)
            }
        }
        following.offered = found
        guard !unread.isEmpty, !recorded.isEmpty else { return }
        for path in unread { following.fingerprints[path] = "" }
        Task {
            let prints = await Self.fingerprints(ofFilesAt: unread)
            for (path, print) in prints { following.fingerprints[path] = print }
            if prints.contains(where: { !$0.value.isEmpty }) { lookForClipsInLogbook() }
        }
    }

    /// By path, read off the main thread: the first mebibyte of each file.
    nonisolated private static func fingerprints(ofFilesAt paths: [String]) async -> [String: String] {
        await Task.detached(priority: .utility) {
            var prints: [String: String] = [:]
            for path in paths { prints[path] = try? ClipMatcher.fingerprint(of: URL(fileURLWithPath: path)).hex }
            return prints
        }.value
    }
}

// MARK: - What the inspector and the menus say of it

extension EditorModel {
    /// Every data file here is the Logbook's to place, or goes with one that is: there is nothing for the
    /// Synchronize panel to line up, and its commands lead to the Logbook.
    var isLinedUpInLogbook: Bool {
        !project.dataInputs.isEmpty && project.dataInputs.allSatisfy { project.followsLogbook($0.id) }
    }

    /// The session, and the clip of it to begin with, that Line Up in Logbook… opens: the selected clip's or
    /// data file's, else the first followed.
    var lineUpTarget: (session: UUID, clip: UUID?)? {
        let selected = selectedInput
        if let link = selected?.logbookClip { return (link.sessionID, link.clipID) }
        let followed = project.followedSessions
        let own = selected?.dataSettings.flatMap { $0.logbookEntryID ?? $0.joinedLogbookEntryID }
        guard let session = followed.first(where: { $0 == own }) ?? followed.first else { return nil }
        // The one still to be lined up, when there is one.
        let waiting = following.sessions[session]?.standings.first { $0.value == .notLinedUp }?.key
        return (session, waiting ?? project.clips(following: session).first?.logbookClip?.clipID)
    }

    /// Whether the Logbook knows where the followed sessions are; before it has been asked, whether the
    /// video's own copy of the line-up says so.
    private var followedAreLinedUp: Bool {
        project.followedSessions.allSatisfy { id in
            following.sessions[id].map { !$0.lineUps.isEmpty } ?? true
        }
    }

    /// Getting Started's step for the line-up (#930): in the Logbook, for a video that follows it.
    var lineUpStep: GettingStartedStep {
        let title = "Line the data up with the clip"
        guard isLinedUpInLogbook else {
            return GettingStartedStep(
                title: title, done: project.isDataLinedUpWithVideo,
                detail: "Timestamps do it automatically for most files; otherwise Auto-Sync by Motion or the wizard.",
                action: .sync)
        }
        let isTrying = ClipLineUps.shared.states.values.contains { value in
            if case .working = value.state { project.followedSessions.contains(value.session) } else { false }
        }
        return GettingStartedStep(
            title: title, done: followedAreLinedUp,
            detail: isTrying
                ? "The Logbook is lining the clip up with its session by its sound and movement."
                : "The Logbook has the clip with its session but could not line them up. Place the clip there, and "
                    + "this video follows.",
            action: .lineUpInLogbook)
    }
}
