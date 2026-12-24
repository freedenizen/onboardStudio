import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

/// The question Follow the Logbook's Line-Up… asks when the video's line-up is not the Logbook's (#930).
struct FollowOffer: Identifiable {
    let sessionID: UUID
    /// The clips that will follow, with their Logbook clips.
    let links: [InputID: LogbookClipLink]
    /// The video's line-up of each clip in the seconds the Logbook counts, which Keep writes there.
    let own: [UUID: Double]
    let words: String
    /// Whether the Logbook can take the video's line-up, and has one of its own to give.
    let canKeep: Bool
    let canTake: Bool
    var id: UUID { sessionID }
}

extension EditorModel {
    /// Whether Follow the Logbook's Line-Up… is offered for a clip or data file: the Logbook has the clip
    /// with a session, and the video does not follow it.
    func followOfferSession(for id: InputID) -> UUID? {
        if let link = following.offered[id] { return link.sessionID }
        guard let entry = project.input(id)?.dataSettings?.logbookEntryID, !project.takesSyncFromLogbook(id) else {
            return nil
        }
        return following.offered.values.contains { $0.sessionID == entry } ? entry : nil
    }

    /// Follow the Logbook's Line-Up…: at once when nothing that plays now would move, else the question which
    /// line-up to keep (`Project.questionToFollow`).
    func offerToFollow(_ sessionID: UUID) {
        let links = following.offered.filter { $0.value.sessionID == sessionID }
        guard !links.isEmpty, let entry = logbookEntry(sessionID) else { return }
        guard let read = reading(links.values.map(\.clipID) + followedClips(of: sessionID), of: entry) else {
            statusMessage =
                following.unreadable.contains(sessionID)
                ? "The session's file could not be found where the Logbook has it, so there is no line-up to follow."
                : "The session's file is still being read. Try again in a moment."
            return
        }
        var linked = project
        linked.link(links)
        let here = linked.lineUps(ofSession: sessionID)
        let ids = Set(links.values.map(\.clipID))
        guard ids.isSubset(of: here.keys) else {
            statusMessage =
                "A clip and its data play at different speeds here, so they are in step nowhere. Give them the same "
                + "Play speed, then follow the Logbook's line-up."
            return
        }
        if read.standings.values.contains(.countsOtherSeconds) {
            statusMessage =
                "The Logbook has this session from another file, and the two cannot be told to count the same "
                + "seconds, so this video cannot follow its line-up."
            return
        }
        let data = project.dataInputs.first { $0.dataSettings?.logbookEntryID == sessionID }
        guard
            let question = project.questionToFollow(
                sessionID, links: links, lineUps: read.lineUps, range: data.flatMap { sessions[$0.id]?.timeRange },
                lengths: clipLengths)
        else { return follow(links) }
        following.offer = offer(question, sessionID, links: links, read: read, entry: entry)
    }

    private func followedClips(of sessionID: UUID) -> [UUID] {
        project.clips(following: sessionID).compactMap { $0.logbookClip?.clipID }
    }

    private func offer(
        _ question: FollowQuestion, _ sessionID: UUID, links: [InputID: LogbookClipLink], read: LogbookFollowing,
        entry: LogbookEntry
    ) -> FollowOffer {
        let isOwnRecording = read.standings.values.contains { standing in
            if case .linedUp(_, .ownSession) = standing { true } else { false }
        }
        let own = question.own.compactMapValues(secondsInLogbook(of: entry))
        let canKeep = !isOwnRecording && !own.isEmpty && own.count == question.own.count
        return FollowOffer(
            sessionID: sessionID, links: links, own: own,
            words: FollowingWording.words(question, canKeep: canKeep, isOwnRecording: isOwnRecording),
            canKeep: canKeep, canTake: !read.lineUps.isEmpty || !canKeep)
    }

    /// From the seconds the project's data file counts to those of the Logbook's.
    private func secondsInLogbook(of entry: LogbookEntry) -> (Double) -> Double? {
        let data = project.dataInputs.first { $0.dataSettings?.logbookEntryID == entry.id }
        guard let data, let own = sessions[data.id], !isFile(of: entry, data),
            let session = countedSession(of: entry)
        else { return { $0 } }
        return { LogbookFollowing.second($0, of: own, in: session) }
    }

    /// Keep This Video's Line-Up: the Logbook takes it, as one step of its Undo, and the video follows. When
    /// the Logbook could not take it the video does not follow: it would be moved to the Logbook's.
    func keepOwnLineUp(_ offer: FollowOffer) {
        let model = LogbookModel.shared
        var isTaken = false
        model.edit(LogbookEditName.settingLineUp, undo: model.windowUndo) { logbook in
            isTaken = try logbook.keepLineUps(offer.own, ofSession: offer.sessionID)
        }
        guard isTaken else {
            statusMessage =
                "The Logbook could not take this video's line-up, so nothing was changed and the video does not "
                + "follow the Logbook."
            return
        }
        ClipLineUps.shared.placedAnew(
            Dictionary(offer.own.keys.map { ($0, [offer.sessionID]) }) { first, _ in first })
        follow(offer.links)
        statusMessage = "The Logbook has this video's line-up now, and the video follows it."
    }

    /// Use the Logbook's: the video's clips and data move into step.
    func takeLogbookLineUp(_ offer: FollowOffer) { follow(offer.links) }

    private func follow(_ links: [InputID: LogbookClipLink]) {
        edit("Follow the Logbook's Line-Up") { $0.link(links) }
        statusMessage = "This video follows the Logbook's line-up of its session."
        if compileReads == nil { followLogbook() }
    }

    /// Stop Following the Logbook: every sync stays as it is, and is the video's own from here on.
    func stopFollowingLogbook(_ sessionID: UUID) {
        edit("Stop Following the Logbook") { $0.stopFollowing(sessionID) }
        statusMessage =
            "This video keeps the line-up it has and no longer follows the Logbook's. Move a clip or its data to "
            + "line them up here."
        if compileReads == nil { followLogbook() }
    }
}
