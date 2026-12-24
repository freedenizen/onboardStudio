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
    /// thread. `mounting` as in `ClipRecord.resolveFile(mounting:)`.
    public static func read(of clip: ClipRecord, mounting: Bool = true) async -> ClipFrameRate {
        guard let file = clip.resolveFile(mounting: mounting) else { return .fileMissing }
        guard let track = try? await AVURLAsset(url: file).loadTracks(withMediaType: .video).first,
            let rate = try? await track.load(.nominalFrameRate), rate > 0
        else { return .unknown }
        return .known(Double(rate))
    }
}

extension ClipRecord {
    /// The recording's length as its files say, every chapter summed as `ClipMatcher` does, for a
    /// clip added without one; `nil` when a file does not say. Not on the main thread.
    public func readLength(mounting: Bool = true) async -> Double? {
        guard let first = resolveFile(mounting: mounting) else { return nil }
        let chapters = chapterPaths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        var length = 0.0
        for file in [first] + chapters {
            guard let time = try? await AVURLAsset(url: file).load(.duration), time.isNumeric else { return nil }
            length += time.seconds
        }
        return length > 0 ? length : nil
    }
}

extension AVPlayer {
    /// Told to play and no longer doing so: the item has run out, or someone paused the player.
    @MainActor public var hasComeToRest: Bool {
        guard rate != 0, let item = currentItem else { return true }
        return item.duration.isNumeric && currentTime() >= item.duration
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
