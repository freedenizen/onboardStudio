import AVFoundation
import Foundation
import ProjectModel
import Testing

@testable import MediaKit

@Suite("A recording as one asset (#516)", .media)
struct RecordingAssetTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")
    static let video = fixtures.appendingPathComponent("test-3s.mp4")
    static let upsideDown = fixtures.appendingPathComponent("test-rot180.mp4")

    @Test func chaptersPlayEndToEnd() async throws {
        let one = try await RecordingAsset.joined([Self.video]).load(.duration).seconds
        let two = try await RecordingAsset.joined([Self.video, Self.video]).load(.duration).seconds
        #expect(abs(one - 3) < 0.1)
        #expect(abs(two - 2 * one) < 0.05)
        let joined = try await RecordingAsset.joined([Self.video, Self.video])
        #expect(try await !joined.loadTracks(withMediaType: .video).isEmpty)
    }

    /// A camera mounted upside down records its turn in the track's transform; chapters joined
    /// into one asset play the same way up as each chapter does (#756).
    @Test func chaptersKeepTheirOrientation() async throws {
        let file = try #require(try await AVURLAsset(url: Self.upsideDown).loadTracks(withMediaType: .video).first)
        let original = try await file.load(.preferredTransform)
        #expect(original != .identity)

        let single = try await RecordingAsset.joined([Self.upsideDown])
        let singleTrack = try #require(try await single.loadTracks(withMediaType: .video).first)
        #expect(try await singleTrack.load(.preferredTransform) == original)

        let joined = try await RecordingAsset.joined([Self.upsideDown, Self.upsideDown])
        let joinedTrack = try #require(try await joined.loadTracks(withMediaType: .video).first)
        #expect(try await joinedTrack.load(.preferredTransform) == original)
    }

    // MARK: - A clip of the Logbook (#934)

    static func clip(_ path: String, chapters: [String] = []) -> ClipRecord {
        ClipRecord(path: path, byteCount: 1, fingerprint: "x", chapterPaths: chapters)
    }

    /// A chapter that is not there is not among them; where the clip has no picture for it is `MissingChapterTests`.
    @Test func aClipIsItsFilesThatAreThere() async throws {
        let clip = Self.clip(Self.video.path, chapters: ["/nowhere/GX020001.MP4", Self.video.path])
        #expect(RecordingAsset.files(of: clip) == [Self.video, Self.video])
        let whole = Self.clip(Self.video.path, chapters: [Self.video.path])
        #expect(try await abs(RecordingAsset.open(whole).asset.load(.duration).seconds - 6) < 0.2)
    }

    /// Gone and not to be read are two things, though neither has a picture.
    @Test func aClipThatCannotBeOpenedSaysWhichItIs() async throws {
        await #expect(throws: RecordingAsset.OpeningProblem.fileMissing) {
            try await RecordingAsset.open(Self.clip("/nowhere/GX010001.MP4", chapters: [Self.video.path]))
        }
        let notes = Self.fixtures.appendingPathComponent("README.md").path
        await #expect(throws: RecordingAsset.OpeningProblem.unreadable) {
            try await RecordingAsset.open(Self.clip(notes, chapters: [Self.video.path]))
        }
    }
}
