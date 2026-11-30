import AVFoundation
import Foundation
import ProjectModel
import TelemetryKit

/// Lines a clip given to a session by hand up with that session (#751), when the camera's clock
/// does not: the video's sound or picture motion against the log's speed, as a project's Auto-Sync
/// by Motion does (`MotionSync`). Only a convincing match is kept.
public enum ClipLineUp {
    /// How it went.
    public enum Outcome: Sendable, Equatable {
        /// The recording's first frame is at this many of the session's own seconds.
        case linedUp(ClipRecord.LineUp)
        /// Nothing in the video matched the log well enough to trust.
        case noMatch
        /// The clip's file is not where it was.
        case fileMissing
    }

    /// A motion match of the video at `url`, `duration` seconds long, against `session`; what
    /// `MotionSync.suggest` answers. A stand-in in tests.
    public typealias Suggest =
        @Sendable (
            _ url: URL, _ duration: Double, _ session: TelemetrySession, _ progress: (@Sendable (Double) -> Void)?
        ) async throws -> MotionSync.Suggestion?

    /// What a project made from the session would find: the first file of the recording, from
    /// its start, as the project's first video input.
    public static let motionSync: Suggest = { url, duration, session, progress in
        try await MotionSync.suggest(
            video: url, videoSync: SyncSettings(), videoDuration: duration, data: session, progress: progress)
    }

    /// Lines `clip` up with the session `sessionID`, read as `session`. Cancellation is passed on.
    public static func lineUp(
        _ clip: ClipRecord, withSession sessionID: UUID, _ session: TelemetrySession,
        suggest: Suggest = motionSync, progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Outcome {
        guard let file = clip.resolveFile() else { return .fileMissing }
        let duration = await firstFileDuration(file) ?? clip.durationSeconds ?? 0
        let suggestion: MotionSync.Suggestion?
        do {
            suggestion = try await suggest(file, duration, session, progress)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A file that cannot be read, or a log with neither speed nor g-forces: nothing to match.
            return .noMatch
        }
        try Task.checkCancellation()
        guard let suggestion, suggestion.isConvincing else { return .noMatch }
        // The video's second 0 is session second `offset` (data seconds minus video seconds).
        return .linedUp(ClipRecord.LineUp(sessionID: sessionID, sessionTime: suggestion.offset))
    }

    /// The length of the recording's first file, which is the one matched.
    private static func firstFileDuration(_ url: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric else { return nil }
        return time.seconds > 0 ? time.seconds : nil
    }
}
