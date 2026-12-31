import AVFoundation
import Foundation
import ProjectModel

/// A camera recording as one asset to play (#516): its first file, and every chapter after it end
/// to end — a GoPro splits a long recording into 4 GB files, and a corner can fall across two.
public enum RecordingAsset {
    public static func joined(_ urls: [URL]) async throws -> AVAsset {
        // One file needs no joining.
        if urls.count == 1, let only = urls.first { return AVURLAsset(url: only) }
        let composition = AVMutableComposition()
        var video: AVMutableCompositionTrack?
        var audio: AVMutableCompositionTrack?
        var cursor = CMTime.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration)
            let range = CMTimeRange(start: .zero, duration: duration)
            if let picture = try await asset.loadTracks(withMediaType: .video).first {
                if video == nil {
                    video = composition.addMutableTrack(
                        withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
                    // The picture plays the way up the camera recorded it, as one file does on its
                    // own (#756). Chapters of one recording share a mount, so the first chapter's
                    // turn stands for them all; a composition track has only one.
                    video?.preferredTransform = try await picture.load(.preferredTransform)
                }
                try video?.insertTimeRange(range, of: picture, at: cursor)
            }
            if let sound = try await asset.loadTracks(withMediaType: .audio).first {
                if audio == nil {
                    audio = composition.addMutableTrack(
                        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                }
                try audio?.insertTimeRange(range, of: sound, at: cursor)
            }
            cursor = CMTimeAdd(cursor, duration)
        }
        return composition
    }
}

/// A clip of the Logbook as an asset: the one place its files are found and opened (#934), for Coaching's Watch, the
/// Analysis picture and the picture beside a start/finish line.
extension RecordingAsset {
    /// Why a clip has no asset.
    public enum OpeningProblem: Error, Equatable {
        /// Its first file is not where the Logbook has it, nor where its bookmark says.
        case fileMissing
        /// A chapter of it cannot be read. One file alone is only found here, and read when it is played.
        case unreadable

        /// As what says why there is no picture has it.
        public var missingPicture: MissingPicture {
            switch self {
            case .fileMissing: .notFound
            case .unreadable: .unreadable
            }
        }
    }

    /// The clip's files that are there, its chapters after the first; `nil` when the first is not. `mounting` as in
    /// `ClipRecord.resolveFile(mounting:)`.
    public static func files(of clip: ClipRecord, mounting: Bool = true) -> [URL]? {
        guard let first = clip.resolveFile(mounting: mounting) else { return nil }
        return [first]
            + clip.chapterPaths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The whole recording. It finds and opens the files, so not on the main thread.
    public static func open(_ clip: ClipRecord, mounting: Bool = true) async throws(OpeningProblem) -> AVAsset {
        guard let files = files(of: clip, mounting: mounting) else { throw .fileMissing }
        guard let asset = try? await joined(files) else { throw .unreadable }
        return asset
    }
}
