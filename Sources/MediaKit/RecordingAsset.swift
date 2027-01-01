import AVFoundation
import Foundation
import ProjectModel

/// A camera recording as one asset to play (#516): its first file, and every chapter after it end
/// to end — a GoPro splits a long recording into 4 GB files, and a corner can fall across two.
public enum RecordingAsset {
    public static func joined(_ urls: [URL]) async throws -> AVAsset {
        // One file needs no joining.
        if urls.count == 1, let only = urls.first { return AVURLAsset(url: only) }
        var joining = Joining()
        for url in urls { try await joining.add(url) }
        return joining.composition
    }

    /// Files put into one composition, each from `cursor` on.
    private struct Joining {
        let composition = AVMutableComposition()
        var cursor = CMTime.zero
        private var video: AVMutableCompositionTrack?
        private var audio: AVMutableCompositionTrack?

        mutating func add(_ url: URL) async throws {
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
    }
}

/// A clip of the Logbook as an asset: the one place its files are found and opened (#934), for Coaching's Watch, the
/// Analysis picture and the picture beside a start/finish line.
extension RecordingAsset {
    /// Why a clip has no asset.
    public enum OpeningProblem: Error, Equatable {
        /// Its first file is not where the Logbook has it, nor where its bookmark says.
        case fileMissing
        /// What is looked at is in later files of it that cannot be found, by name (#1086).
        case laterFilesMissing([String])
        /// A chapter of it cannot be read. One file alone is only found here, and read when it is played.
        case unreadable

        /// As what says why there is no picture has it.
        public var missingPicture: MissingPicture {
            switch self {
            case .fileMissing: .notFound
            case .laterFilesMissing(let names): .filesNotFound(names)
            case .unreadable: .unreadable
            }
        }
    }

    /// A clip opened: what plays, and the stretch of it that does not (#1086).
    public struct Opened {
        public let asset: AVAsset
        /// Its later files that cannot be found; `nil` when it has them all.
        public let missing: MissingFiles?

        /// The part of `range`, in the recording's seconds, that has a picture; throws when it is all in files that are
        /// missing.
        public func pictured(of range: ClosedRange<Double>) throws(OpeningProblem) -> ClosedRange<Double> {
            guard let missing else { return range }
            guard let pictured = missing.pictured(of: range) else { throw .laterFilesMissing(missing.names) }
            return pictured
        }
    }

    /// The clip's files that are there, its chapters after the first; `nil` when the first is not. `mounting` as in
    /// `ClipRecord.resolveFile(mounting:)`.
    public static func files(of clip: ClipRecord, mounting: Bool = true) -> [URL]? {
        places(of: clip, mounting: mounting)?.filter(\.isThere).map(\.file)
    }

    /// Where each of the clip's files is, and whether it is there; `nil` when the first is not. Only the first has a
    /// bookmark, so when that finds it in another folder its chapters are looked for beside it, as the camera wrote
    /// them.
    private static func places(of clip: ClipRecord, mounting: Bool) -> [(file: URL, isThere: Bool)]? {
        guard let first = clip.resolveFile(mounting: mounting) else { return nil }
        func isThere(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        let hasMoved = !isThere(URL(fileURLWithPath: clip.path))
        return [(first, true)]
            + clip.chapterPaths.map { path in
                let kept = URL(fileURLWithPath: path)
                if isThere(kept) { return (kept, true) }
                let beside = first.deletingLastPathComponent().appending(path: kept.lastPathComponent)
                return hasMoved && isThere(beside) ? (beside, true) : (kept, false)
            }
    }

    /// The whole recording, each file where it was recorded: one after a missing one is not moved up into its place
    /// (#1086). It finds and opens the files, so not on the main thread.
    public static func open(_ clip: ClipRecord, mounting: Bool = true) async throws(OpeningProblem) -> Opened {
        guard let places = places(of: clip, mounting: mounting) else { throw .fileMissing }
        do {
            guard let firstGone = places.firstIndex(where: { !$0.isThere }),
                let lastGone = places.lastIndex(where: { !$0.isThere })
            else { return Opened(asset: try await joined(places.map(\.file)), missing: nil) }
            var joining = Joining()
            for place in places[..<firstGone] { try await joining.add(place.file) }
            let start = joining.cursor.seconds
            var end = Double.infinity
            let after = places[(lastGone + 1)...].map(\.file)
            var length = 0.0
            for file in after { length += try await AVURLAsset(url: file).load(.duration).seconds }
            // Counted back from the length the Logbook has. One that leaves the missing files no time was read without
            // them, and does not say where they end.
            if let whole = clip.durationSeconds, whole - length > start + leastMissing {
                end = whole - length
                joining.cursor = CMTime(seconds: end, preferredTimescale: 90_000)
                for file in after { try await joining.add(file) }
            }
            let names = places.filter { !$0.isThere }.map(\.file.lastPathComponent)
            return Opened(
                asset: joining.composition, missing: MissingFiles(names: names, start: start, end: end))
        } catch {
            throw .unreadable
        }
    }

    /// Seconds: less than this is what two readings of the same files' lengths may differ by, and no file.
    private static let leastMissing = 0.1
}
