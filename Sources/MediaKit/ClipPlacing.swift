import AVFoundation
import Foundation
import ProjectModel
import TelemetryKit

/// Where a recording sits on the clock of the session it filmed (#928): the one routine behind the
/// Logbook's line-up and the editor's, which used to be two and could give two answers for one
/// clip. The clocks are asked first; when they disagree, or one side has none, the clip's sound or
/// picture motion is matched against the log's speed (`MotionSync`).
///
/// The editor takes the two steps one at a time — a driver can ask for either — and applies a weak
/// match with a word of warning, since the driver is there to see it. The Logbook goes through
/// `place`, which keeps only a convincing one: nobody is watching when it is made.
public enum ClipPlacing {
    /// How a place was reached.
    public enum How: Sendable, Equatable {
        /// By the clocks, with where the clip's came from.
        case clock(String)
        /// By the clip's sound or picture motion.
        case motion(MotionSync.Suggestion)
        /// The driver had set it already.
        case byHand
    }

    public struct Place: Sendable, Equatable {
        /// The session's own seconds at the recording's first frame.
        public let sessionTime: Double
        /// The same as the editor keeps it: the data's sync, following the clip's own.
        public let sync: SyncSettings
        public let how: How

        /// The clip's clock, when the clocks placed it.
        public var clock: String? { if case .clock(let name) = how { name } else { nil } }
        /// The match, when the clip's sound or movement placed it.
        public var match: MotionSync.Suggestion? { if case .motion(let match) = how { match } else { nil } }
        /// Sure enough to keep without the driver looking: anything but a weak match.
        public var isConvincing: Bool { match?.isConvincing ?? true }

        /// What the Logbook keeps with the clip: a line-up worked out from the clip, and only that.
        /// `nil` for a place the clocks or the driver gave: the clip has those itself, and kept here
        /// it would be reported as lined up by its sound and movement.
        public func lineUpToKeep(withSession id: UUID) -> ClipRecord.LineUp? {
            guard case .motion = how else { return nil }
            return ClipRecord.LineUp(sessionID: id, sessionTime: sessionTime, origin: .soundAndMovement)
        }
    }

    /// How placing a clip of the Logbook went.
    public enum Outcome: Sendable, Equatable {
        case placed(Place)
        /// Neither the clocks nor anything in the clip places it well enough to trust.
        case noMatch
        /// The clip's file is not where it was.
        case fileMissing
    }

    /// A motion match of the clip at `url`, `duration` seconds long, against `session`; what
    /// `MotionSync.suggest` answers. A stand-in in tests.
    public typealias Suggest =
        @Sendable (
            _ url: URL, _ videoSync: SyncSettings, _ duration: Double, _ session: TelemetrySession,
            _ progress: (@Sendable (Double) -> Void)?
        ) async throws -> MotionSync.Suggestion?

    public static let motionSync: Suggest = { url, videoSync, duration, session, progress in
        try await MotionSync.suggest(
            video: url, videoSync: videoSync, videoDuration: duration, data: session, progress: progress)
    }

    // MARK: - The two steps

    /// By the clocks: the recording began at `start`, by the clock named there, and ran for
    /// `runTime` seconds, every chapter. `video` is the sync of the clip in a project. `nil` when
    /// the clocks put the recording outside the session, or the session has none.
    public static func byClocks(
        start: (epoch: Double, source: String), runTime: Double, session: TelemetrySession,
        video: SyncSettings = .identity
    ) -> Place? {
        guard
            let suggestion = TimestampSync.suggest(
                data: session, video: video, videoStartEpoch: start.epoch, videoDuration: runTime,
                videoClock: start.source),
            let sessionTime = session.sessionTime(forEpoch: start.epoch)
        else { return nil }
        return Place(sessionTime: sessionTime, sync: suggestion.sync, how: .clock(suggestion.videoClock))
    }

    /// By the sound or the movement of the recording's first file, `duration` seconds long. A weak
    /// match is answered too: see `Place.isConvincing`.
    public static func byMotion(
        file: URL, duration: Double, session: TelemetrySession, video: SyncSettings = .identity,
        suggest: Suggest = motionSync, progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Place? {
        guard let match = try await suggest(file, video, duration, session, progress) else { return nil }
        // The clip's second 0 is session second `offset` (data seconds minus video seconds).
        return Place(sessionTime: match.offset, sync: match.sync, how: .motion(match))
    }

    // MARK: - A clip of the Logbook

    /// Places `clip` against the session `sessionID`, read as `session`: where the driver put it,
    /// else by the clocks, else by its picture, as a video made from the session would.
    /// Cancellation is passed on.
    public static func place(
        _ clip: ClipRecord, inSession sessionID: UUID, _ session: TelemetrySession,
        suggest: Suggest = motionSync, progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Outcome {
        if let kept = clip.lineUp, kept.sessionID == sessionID, kept.origin == .byHand {
            let sync = SyncSettings.identity.syncOfData(whereFirstFrameIsAt: kept.sessionTime)
            return .placed(Place(sessionTime: kept.sessionTime, sync: sync, how: .byHand))
        }
        // A session with no samples has no time for the recording to be inside of.
        if let recordedAt = clip.recordedAt, session.timeRange != nil,
            let place = byClocks(
                start: (recordedAt.timeIntervalSince1970, clip.clock ?? "clock"), runTime: clip.durationSeconds ?? 0,
                session: session)
        {
            return .placed(place)
        }
        let outcome = try await match(clip, session, suggest: suggest, progress: progress)
        if case .placed(let place) = outcome, !place.isConvincing { return .noMatch }
        return outcome
    }

    /// Places `clip` by its sound and movement alone, whatever its clock says: what the driver asks
    /// for with **Match Sound and Movement** (#929). A weak match is answered too, as in the
    /// editor, since the driver is there to see it: see `Place.matchSentence`. Cancellation is
    /// passed on.
    public static func match(
        _ clip: ClipRecord, _ session: TelemetrySession, suggest: Suggest = motionSync,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Outcome {
        guard let file = clip.resolveFile() else { return .fileMissing }
        let duration = await firstFileDuration(file) ?? clip.durationSeconds ?? 0
        let place: Place?
        do {
            place = try await byMotion(
                file: file, duration: duration, session: session, suggest: suggest, progress: progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A file that cannot be read, or a log with neither speed nor g-forces: nothing to match.
            return .noMatch
        }
        try Task.checkCancellation()
        return place.map(Outcome.placed) ?? .noMatch
    }

    /// The length of the recording's first file, which is the one matched.
    private static func firstFileDuration(_ url: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric else { return nil }
        return time.seconds > 0 ? time.seconds : nil
    }
}
