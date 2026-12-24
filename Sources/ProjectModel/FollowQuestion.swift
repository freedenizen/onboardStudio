import Foundation

/// What Follow the Logbook's Line-Up… asks before it moves anything (#930): whether to keep the video's own
/// line-up, which the Logbook then takes, or to use the Logbook's.
public struct FollowQuestion: Equatable, Sendable {
    /// The clips whose line-up here is not the Logbook's, by how much; each part of a split clip its own.
    public let moves: [FollowingWording.Move]
    /// The clips the Logbook has not lined up.
    public let notLinedUp: [String]
    /// The clips that do not follow, whatever the answer.
    public let staying: [String]
    /// The video's own line-up of each clip that the Logbook has elsewhere or nowhere, in the seconds of the
    /// session's data here: what the Logbook takes when it is kept. Empty when the Logbook cannot take
    /// it, because following it would still move something here.
    public let own: [UUID: Double]
}

extension Project {
    /// Gives each clip its Logbook clip.
    public mutating func link(_ links: [InputID: LogbookClipLink]) {
        for index in inputs.indices {
            if let link = links[inputs[index].id] { inputs[index].logbookClip = link }
        }
    }

    /// The question to ask before the clips in `links` follow their session; `nil` when nothing that plays
    /// now would move, and there is no line-up here that the Logbook lacks.
    ///
    /// - Parameters:
    ///   - sessionID: the session.
    ///   - links: the clips that would follow, with their Logbook clips.
    ///   - lineUps: the Logbook's line-up, in the seconds of the session's data here.
    ///   - range: when that data runs, in its own seconds; `nil` when it is not known.
    ///   - lengths: how long each clip's recording runs, where known.
    /// - Returns: the question, or `nil` to follow at once.
    public func questionToFollow(
        _ sessionID: UUID, links: [InputID: LogbookClipLink], lineUps: [UUID: Double],
        range: ClosedRange<Double>?, lengths: [InputID: Double]
    ) -> FollowQuestion? {
        var linked = self
        linked.link(links)
        let clips = linked.clips(following: sessionID)
        let playing = linked.data(following: sessionID).contains { plays($0, range: range, lengths: lengths) }
        var here = linked.lineUpsByInput(ofSession: sessionID)
        if !playing {
            // Beside data that plays nothing the clips are lined up with each other only: the first that the
            // Logbook has is where the Logbook has it.
            let anchor = clips.first { here[$0.id] != nil && $0.logbookClip.map { lineUps[$0.clipID] != nil } == true }
            guard let anchor, let link = anchor.logbookClip, let mine = here[anchor.id],
                let theirs = lineUps[link.clipID]
            else { return nil }
            here = here.mapValues { $0 + theirs - mine }
        }

        let moves = clips.compactMap { clip -> FollowingWording.Move? in
            guard let link = clip.logbookClip, let mine = here[clip.id], let theirs = lineUps[link.clipID],
                abs(mine - theirs) > halfFrame
            else { return nil }
            return FollowingWording.Move(clip: clip.label, seconds: mine - theirs)
        }
        let without = clips.filter { $0.logbookClip.map { lineUps[$0.clipID] == nil } ?? false }
        let isMoving = linked.moves(sessionID, by: lineUps, lengths: lengths, dataPlays: playing)
        guard isMoving || (playing && !without.isEmpty) else { return nil }

        var own: [UUID: Double] = [:]
        for clip in clips {
            if let link = clip.logbookClip, own[link.clipID] == nil { own[link.clipID] = here[clip.id] }
        }
        let canKeep =
            clips.allSatisfy { here[$0.id] != nil }
            && !linked.moves(sessionID, by: own, lengths: lengths, dataPlays: playing)
        // One the Logbook has at the same place is left as it is there, by the camera's clock perhaps.
        own = own.filter { id, mine in lineUps[id].map { abs($0 - mine) > halfFrame } ?? true }
        let following = Set(clips.map(\.id))
        return FollowQuestion(
            moves: moves, notLinedUp: without.map(\.label),
            staying: videoInputs.filter { !following.contains($0.id) }.map(\.label), own: canKeep ? own : [:])
    }

    private var halfFrame: Double { 0.5 / max(settings.frameRate, 1) }

    /// Whether any clip is on the timeline while the data runs. Data that is where it was added, in seconds
    /// counted from 1970 say, plays nothing, and moving it changes no picture.
    private func plays(_ data: Input, range: ClosedRange<Double>?, lengths: [InputID: Double]) -> Bool {
        guard let range, data.sync.playSpeed > 0 else { return true }
        let start = data.sync.projectTime(forInputTime: range.lowerBound)
        let end = data.sync.projectTime(forInputTime: range.upperBound)
        return videoInputs.contains { clip in
            guard let span = playedSpan(of: clip.id, lengths) else { return true }
            return span.lowerBound < end && span.upperBound > start
        }
    }

    /// Whether following `lineUps` puts anything somewhere else by more than half a frame: a clip, a second
    /// logger, a camera's telemetry, and the session's data when that plays.
    private func moves(
        _ sessionID: UUID, by lineUps: [UUID: Double], lengths: [InputID: Double], dataPlays: Bool
    ) -> Bool {
        var after = self
        after.follow(sessionID, lineUps: lineUps, lengths: lengths)
        return inputs.contains { input in
            guard dataPlays || input.dataSettings?.logbookEntryID != sessionID, let new = after.input(input.id)?.sync
            else { return false }
            let apart = new.inputTimeAtProjectStart - input.sync.inputTimeAtProjectStart
            return new.playSpeed != input.sync.playSpeed || abs(apart) > halfFrame * input.sync.playSpeed
        }
    }
}
