import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - Clips added by hand and the Logbook (#930)

extension EditorModel {
    /// What a file just added waited for its first reading for: its place, the circuit, the details, and its
    /// entry in the Logbook, the data's before the clips'.
    func finishAddingFiles() {
        applyPendingAutoSync()
        applyPendingTrackDefinition()
        applyPendingDetails()
        enterPendingInLogbook()
        askForClips()
    }

    /// Called after every compile: a clip the driver added beside a session's data is entered in the Logbook
    /// with that session, and follows it, when the clocks or a convincing match of its sound and movement put
    /// it there. When neither does, or the Logbook has it with another session, it keeps a sync of its own
    /// and the Synchronize panel. **Only for a clip just added**: opening a project enters nothing.
    func askForClips() {
        following.unasked.removeAll { project.input($0).map { $0.logbookClip != nil } ?? true }
        guard !following.unasked.isEmpty, UserDefaults.standard.value(for: Preferences.logbookAutoAdd),
            // Its file's match is this one's, and the data just added is entered first.
            motionSyncTask == nil, pendingLogbook.isEmpty, let loaded
        else { return }
        let clips = following.unasked.filter { !following.asking.contains($0) && loaded.mediaInfo[$0] != nil }
        let entries = project.dataInputs.compactMap { $0.dataSettings?.logbookEntryID }.compactMap(logbookEntry)
        guard !clips.isEmpty, !entries.isEmpty else { return }
        var read: [(LogbookEntry, TelemetrySession)] = []
        for entry in entries where !following.unreadable.contains(entry.id) {
            // Being read: this is asked again when it has been.
            guard let session = countedSession(of: entry) else { return }
            read.append((entry, session))
        }
        guard !read.isEmpty else { return }
        following.asking.formUnion(clips)
        let syncs = dataSyncs
        let days = logbookDays
        let asked = clips.compactMap { project.input($0) }.map { clip in
            AskedClip(id: clip.id, files: files(of: clip), match: matches(of: clip.id, in: read.map(\.0)))
        }
        Task {
            var found: [InputID: ClipRecord] = [:]
            for clip in asked { found[clip.id] = await Self.place(clip, among: read, days: days) }
            following.asking.subtract(clips)
            following.unasked.removeAll(where: clips.contains)
            enter(found, syncsBefore: syncs)
        }
    }

    private struct AskedClip: Sendable {
        let id: InputID
        let files: [URL]
        /// Matches against the data of an entry that have been made already.
        let match: [UUID: ClipPlacing.Outcome]
    }

    private var dataSyncs: [InputID: SyncSettings] {
        Dictionary(project.dataInputs.map { ($0.id, $0.sync) }) { first, _ in first }
    }

    private func files(of clip: Input) -> [URL] {
        guard case .video(let settings) = clip.kind else { return [] }
        return [loaded?.mediaURLs[clip.id] ?? location.resolve(clip.source)]
            + settings.clips.map { location.resolve($0.source) }
    }

    private func matches(of clip: InputID, in entries: [LogbookEntry]) -> [UUID: ClipPlacing.Outcome] {
        guard let made = following.matched, made.clip == clip, let data = project.input(made.data),
            let entry = entries.first(where: { $0.id == data.dataSettings?.logbookEntryID }),
            // The match is in the seconds of the project's file: the Logbook's too only when it has that one.
            data.dataSettings?.trim == TrimRange.none, isFile(of: entry, data)
        else { return [:] }
        return [entry.id: made.place.map(ClipPlacing.Outcome.placed) ?? .noMatch]
    }

    /// The Logbook's clip the file is, or a new record of it given to the first session it belongs to.
    private static func place(
        _ clip: AskedClip, among sessions: [(LogbookEntry, TelemetrySession)], days: [TrackDay]
    ) async -> ClipRecord? {
        guard let first = clip.files.first else { return nil }
        let chapters = Array(clip.files.dropFirst())
        return await Task.detached(priority: .utility) {
            if let kept = ProjectLogbook.clip(at: first, in: days), let session = kept.sessionID {
                return sessions.contains { $0.0.id == session } ? kept : nil
            }
            for (entry, session) in sessions {
                let placed = try? await ProjectLogbook.placing(
                    first, chapters: chapters, inSession: entry, session, known: clip.match[entry.id])
                if let placed { return placed }
            }
            return nil
        }.value
    }

    /// Enters the clips in the Logbook and lets them follow, but for one whose session's data is kept where
    /// it is: by another clip's sync, or by the driver's own, made while the Logbook was looking.
    private func enter(_ found: [InputID: ClipRecord], syncsBefore: [InputID: SyncSettings]) {
        var joining: [UUID: [(id: InputID, link: LogbookClipLink)]] = [:]
        for (id, record) in found where project.input(id) != nil {
            guard let kept = try? ProjectLogbook.enter(clip: record, into: AppLogbook.shared),
                let session = kept.sessionID
            else { continue }
            joining[session, default: []].append((id, LogbookClipLink(clipID: kept.id, sessionID: session)))
        }
        guard !joining.isEmpty else { return }
        LogbookModel.shared.reload()
        for (session, clips) in joining {
            let name = clips.compactMap { project.input($0.id)?.label }.first ?? "The clip"
            let holding = project.clipsHolding(
                session, against: Set(clips.map(\.id)), neverPlaced: following.addedData)
            let movedByHand = project.dataInputs.contains {
                $0.dataSettings?.logbookEntryID == session && syncsBefore[$0.id] != nil && syncsBefore[$0.id] != $0.sync
            }
            if !holding.isEmpty {
                statusMessage = FollowingWording.keepsItsOwn(name, besides: holding.map(\.label))
            } else if movedByHand, !project.followedSessions.contains(session) {
                statusMessage = FollowingWording.keepsYours(name)
            } else {
                // Part of adding them (#867): its Undo takes the clip and all of this away.
                document.apply(nil, name: "Enter in Logbook") { project in
                    for clip in clips {
                        guard let index = project.inputs.firstIndex(where: { $0.id == clip.id }) else { continue }
                        project.inputs[index].logbookClip = clip.link
                    }
                }
                following.arriving.formUnion(clips.map(\.id))
                syncFromDocument()
            }
        }
        // Those that keep their own sync are offered the Logbook's.
        if compileReads == nil { followLogbook() }
    }

    /// Whether the file at `url`, chosen for a clip whose own is missing, is the recording it was: as the
    /// Logbook knows it, or by its name when the Logbook does not have it.
    func isSameRecording(_ input: Input, at url: URL) -> Bool {
        guard let link = input.logbookClip else { return true }
        if let clip = logbookDays.flatMap(\.clips).first(where: { $0.id == link.clipID }), !clip.fingerprint.isEmpty {
            return (try? ClipMatcher.fingerprint(of: url).hex) == clip.fingerprint
        }
        return location.resolve(input.source).lastPathComponent == url.lastPathComponent
    }
}
