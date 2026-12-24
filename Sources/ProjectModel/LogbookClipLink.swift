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

    /// Whether a clip added now may follow the session. Not when the project has the session's data
    /// beside clips that keep a sync of their own, as one saved before schema 19 does: following would
    /// move that data away from them.
    public func mayFollow(_ sessionID: UUID) -> Bool {
        guard clips(following: sessionID).isEmpty else { return true }
        return !dataInputs.contains { $0.dataSettings?.logbookEntryID == sessionID }
            || !videoInputs.contains { $0.logbookClip == nil }
    }

    /// Lets go of the Logbook's line-up: every sync stays as it is and is the project's own.
    public mutating func stopFollowing(_ sessionID: UUID) {
        for index in inputs.indices where inputs[index].logbookClip?.sessionID == sessionID {
            inputs[index].logbookClip = nil
        }
    }
}
