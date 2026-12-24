import AVFoundation
import Foundation
import ProjectModel

/// What the Logbook's Line Up… needs of a clip's file (#929).
public enum ClipFrameRate: Sendable, Equatable {
    case known(Double)
    /// The file is not where it was.
    case fileMissing
    /// The file is there and does not say.
    case unknown

    public var framesPerSecond: Double? { if case .known(let rate) = self { rate } else { nil } }

    /// The rate of the recording's first file. It finds and opens the file, so not on the main
    /// thread.
    public static func read(of clip: ClipRecord) async -> ClipFrameRate {
        guard let file = clip.resolveFile() else { return .fileMissing }
        guard let track = try? await AVURLAsset(url: file).loadTracks(withMediaType: .video).first,
            let rate = try? await track.load(.nominalFrameRate), rate > 0
        else { return .unknown }
        return .known(Double(rate))
    }
}

extension ClipPlacing.Place {
    /// What a match the driver asked for in the Logbook came to, in the editor's words; a weak one
    /// is applied with a word of warning. `nil` for a place that was not matched.
    public var matchSentence: String? {
        guard let match else { return nil }
        let by = "Lined up by \(MotionSync.Suggestion.words(source: match.source, channel: match.channel))"
        return isConvincing
            ? "\(by): a good match."
            : "\(by), but the match is weak: check it at a braking point. Undo takes it back."
    }
}
