import Foundation

/// The Logbook clip a video input is (#930). A clip that has one takes where its session sits in it
/// from the Logbook (`ClipRecord.start(inSession:)`), and so does the data of that session; `Input.sync`
/// is then the file's copy, which is what the command line and a Mac without that Logbook render.
/// Where the clip sits on the timeline, its head trim and its speed stay the project's own.
public struct LogbookClipLink: Hashable, Codable, Sendable {
    /// `ClipRecord.id`.
    public var clipID: UUID
    /// The Logbook session the clip was lined up with, `LogbookEntry.id`: which data goes with it, known
    /// without the Logbook.
    public var sessionID: UUID

    public init(clipID: UUID, sessionID: UUID) {
        self.clipID = clipID
        self.sessionID = sessionID
    }
}

extension Input {
    /// The Logbook clip a video input follows; always `nil` for any other input, and not settable there.
    public var logbookClip: LogbookClipLink? {
        get {
            guard case .video(let settings) = kind else { return nil }
            return settings.logbookClip
        }
        set {
            guard case .video(var settings) = kind else { return }
            settings.logbookClip = newValue
            kind = .video(settings)
        }
    }
}

// MARK: - Which inputs follow

extension Project {
    /// The Logbook sessions whose line-up this project follows, in the order of their first clips.
    public var followedSessions: [UUID] {
        var found: [UUID] = []
        for case let link? in inputs.map(\.logbookClip) where !found.contains(link.sessionID) {
            found.append(link.sessionID)
        }
        return found
    }

    /// The clips that follow the session's line-up, in the project's order.
    public func clips(following sessionID: UUID) -> [Input] {
        inputs.filter { $0.logbookClip?.sessionID == sessionID }
    }

    /// The data that follows it: the session's own file, once a clip of the session follows.
    public func data(following sessionID: UUID) -> [Input] {
        guard inputs.contains(where: { $0.logbookClip?.sessionID == sessionID }) else { return [] }
        return dataInputs.filter { $0.dataSettings?.logbookEntryID == sessionID }
    }

    /// The clips that keep the session's data where it is by a sync of their own, so that no other clip can
    /// take it to the Logbook's line-up: following would move the data away from them, and nobody can tell
    /// from the file whether one was lined up with it, as in a project saved before schema 19. None once a
    /// clip of the session follows, and none when nothing has lined the data up with anything.
    ///
    /// - Parameters:
    ///   - sessionID: the session the data is of.
    ///   - joining: the clips about to follow, which hold nothing against themselves.
    ///   - neverPlaced: data added since the project was opened. While it is still where it was added, a
    ///     title or an intro that was there first is not in step with it, and does not keep it (#930). For
    ///     data that came with the file the same place says nothing: a camera's own GPS belongs there.
    /// - Returns: those clips, in the video's order.
    public func clipsHolding(
        _ sessionID: UUID, against joining: Set<InputID> = [], neverPlaced: Set<InputID> = []
    ) -> [Input] {
        guard clips(following: sessionID).isEmpty else { return [] }
        let data = dataInputs.filter { $0.dataSettings?.logbookEntryID == sessionID }
        guard data.contains(where: { !neverPlaced.contains($0.id) || $0.sync != .identity }) else { return [] }
        return videoInputs.filter { $0.logbookClip == nil && !joining.contains($0.id) }
    }

    /// Whether where this data sits is the Logbook's line-up and nothing else: the session's own file, once
    /// a clip of the session follows, and the file of another of its loggers that follows how the two are lined up.
    public func takesSyncFromLogbook(_ dataID: InputID) -> Bool {
        if takesLineUpFromLogbook(dataID) { return true }
        guard let entry = input(dataID)?.dataSettings?.logbookEntryID else { return false }
        return followedSessions.contains(entry)
    }

    /// Whether where this data sits is the Logbook's to say, or goes with what is: the data of a session
    /// that a clip here follows, another logger kept beside it, or a camera's own telemetry beside a clip
    /// that follows. The last two have a sync to look at still, but none to work out against a clip.
    public func followsLogbook(_ dataID: InputID) -> Bool {
        guard let input = input(dataID), let settings = input.dataSettings else { return false }
        let followed = Set(followedSessions)
        if let own = settings.logbookEntryID, followed.contains(own) { return true }
        if let joined = settings.joinedLogbookEntryID, followed.contains(joined) { return true }
        return videoInputs.contains { $0.logbookClip != nil && input.isTelemetry(of: $0) }
    }

    /// Lets go of the Logbook's line-up: every sync stays as it is and is the project's own.
    public mutating func stopFollowing(_ sessionID: UUID) {
        for index in inputs.indices where inputs[index].logbookClip?.sessionID == sessionID {
            inputs[index].logbookClip = nil
        }
    }
}
