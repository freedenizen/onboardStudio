import Foundation
import Testing

@testable import MediaKit
@testable import ProjectModel
@testable import TelemetryKit

@Suite("What the Logbook's Line Up asks of a clip's file (#929)")
struct ClipLineUpTests {
    static func suggestion(prominence: Double, agrees: Bool = true) -> MotionSync.Suggestion {
        var match = MotionSync.Suggestion(
            sync: SyncSettings(startPositionInInput: 12), offset: 12, score: 0.9, prominence: prominence,
            channel: "speed", source: "audio loudness")
        match.secondLook = .init(agrees: agrees, score: 1, prominence: 1, hasRival: true)
        return match
    }

    /// Its clock puts it inside the session, which `ClipPlacing.place` would go by.
    static func clip(at url: URL) -> ClipRecord {
        ClipRecord(
            path: url.path, byteCount: 1, fingerprint: "x", durationSeconds: 3,
            recordedAt: ClipPlacementClock.began, clock: "GoPro GPS clock", sessionID: UUID(), matchedBy: .clock)
    }

    enum ClipPlacementClock { static let began = Date(timeIntervalSince1970: 1_000_010) }

    static let session = TelemetrySession(
        info: SessionInfo(sourceFormat: "test", createdAt: Date(timeIntervalSince1970: 1_000_000)),
        channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 600], values: [1, 2])])

    @Test func aMatchAskedForIsMadeWhateverTheClockSaysAndAWeakOneIsAnswered() async throws {
        let clip = Self.clip(at: try MediaFixtures.video)
        for (match, words) in [
            (Self.suggestion(prominence: 0.5), "a good match."),
            (Self.suggestion(prominence: 0.5, agrees: false), "but the match is weak"),
        ] {
            let outcome = try await ClipPlacing.match(clip, Self.session, suggest: { _, _, _, _, _ in match })
            guard case .placed(let place) = outcome else {
                Issue.record("not placed: \(outcome)")
                continue
            }
            #expect(place.sessionTime == 12 && place.isConvincing == match.isConvincing)
            let sentence = try #require(place.matchSentence)
            #expect(sentence.hasPrefix("Lined up by the clip's sound") && sentence.contains(words), "\(sentence)")
            // The editor's panel is not where a driver in the Logbook checks it.
            #expect(!sentence.contains("Synchronize"))
        }
        // The clocks' own place says nothing of a match.
        let byClock = ClipPlacing.Place(sessionTime: 10, sync: .identity, how: .clock("GoPro GPS clock"))
        #expect(byClock.matchSentence == nil)
    }

    @Test func aMatchThatCannotBeMadeSaysWhich() async throws {
        let clip = Self.clip(at: try MediaFixtures.video)
        #expect(try await ClipPlacing.match(clip, Self.session, suggest: { _, _, _, _, _ in nil }) == .noMatch)
        let gone = Self.clip(at: URL(fileURLWithPath: "/nowhere/GX010001.MP4"))
        #expect(try await ClipPlacing.match(gone, Self.session) == .fileMissing)
        await #expect(throws: CancellationError.self) {
            _ = try await ClipPlacing.match(clip, Self.session, suggest: { _, _, _, _, _ in throw CancellationError() })
        }
    }

    @Test func theFrameRateIsTheFilesOwn() async throws {
        let rate = await ClipFrameRate.read(of: Self.clip(at: try MediaFixtures.video))
        let known = try #require(rate.framesPerSecond)
        #expect(abs(known - 30) < 0.01)
        let gone = await ClipFrameRate.read(of: Self.clip(at: URL(fileURLWithPath: "/nowhere/GX010001.MP4")))
        #expect(gone == .fileMissing && gone.framesPerSecond == nil)
        let log = await ClipFrameRate.read(of: Self.clip(at: URL(fileURLWithPath: #filePath)))
        #expect(log == .unknown)
    }
}
