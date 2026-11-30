import Foundation
import Testing

@testable import MediaKit
@testable import ProjectModel
@testable import TelemetryKit

/// A stand-in for the motion match, which says how often it was asked.
private final class StandInSync: @unchecked Sendable {
    let answer: MotionSync.Suggestion?
    let failure: (any Error)?
    private let lock = NSLock()
    private var asked: [(url: URL, duration: Double)] = []

    init(answer: MotionSync.Suggestion? = nil, failure: (any Error)? = nil) {
        self.answer = answer
        self.failure = failure
    }

    var calls: [(url: URL, duration: Double)] { lock.withLock { asked } }

    var suggest: ClipLineUp.Suggest {
        { url, duration, _, _ in
            self.lock.withLock { self.asked.append((url, duration)) }
            if let failure = self.failure { throw failure }
            return self.answer
        }
    }

    static func suggestion(offset: Double, score: Double, prominence: Double) -> MotionSync.Suggestion {
        MotionSync.Suggestion(
            sync: SyncSettings(startPositionInInput: offset), offset: offset, score: score, prominence: prominence,
            channel: "speed", source: "audio loudness")
    }
}

@Suite("Lining a clip given by hand up with its session (#751)")
struct ClipLineUpTests {
    static let sessionID = UUID()
    static let session = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [], laps: [])

    static func clip(at url: URL) -> ClipRecord {
        ClipRecord(
            path: url.path, byteCount: 1, fingerprint: "x", durationSeconds: 1_000,
            recordedAt: Date(timeIntervalSince1970: 0), sessionID: sessionID, matchedBy: .byHand)
    }

    @Test func aConvincingMatchIsKeptAsTheSessionSecondOfTheFirstFrame() async throws {
        let video = try MediaFixtures.video
        let sync = StandInSync(answer: StandInSync.suggestion(offset: 1_234.5, score: 0.9, prominence: 0.1))
        let outcome = try await ClipLineUp.lineUp(
            Self.clip(at: video), withSession: Self.sessionID, Self.session, suggest: sync.suggest)
        #expect(outcome == .linedUp(ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 1_234.5)))
        // The recording's first file, for as long as that file runs, as a project matches it.
        #expect(sync.calls.map(\.url) == [video])
        #expect(abs((sync.calls.first?.duration ?? 0) - 3) < 0.1, "\(sync.calls)")
    }

    @Test func aWeakMatchIsNotShownAsIfItWereRight() async throws {
        let video = try MediaFixtures.video
        let weak = StandInSync(answer: StandInSync.suggestion(offset: 50, score: 0.55, prominence: 0.1))
        #expect(
            try await ClipLineUp.lineUp(
                Self.clip(at: video), withSession: Self.sessionID, Self.session, suggest: weak.suggest) == .noMatch)
        let none = StandInSync()
        #expect(
            try await ClipLineUp.lineUp(
                Self.clip(at: video), withSession: Self.sessionID, Self.session, suggest: none.suggest) == .noMatch)
        // A log with nothing to match against, or a video that cannot be read: no match either.
        let unreadable = StandInSync(failure: MotionSync.MotionError.noMotionChannel)
        #expect(
            try await ClipLineUp.lineUp(
                Self.clip(at: video), withSession: Self.sessionID, Self.session, suggest: unreadable.suggest)
                == .noMatch)
    }

    @Test func aClipWhoseFileIsGoneIsNotMatched() async throws {
        let gone = FileManager.default.temporaryDirectory.appending(path: "gone-\(UUID().uuidString).mp4")
        let sync = StandInSync(answer: StandInSync.suggestion(offset: 1, score: 1, prominence: 1))
        #expect(
            try await ClipLineUp.lineUp(
                Self.clip(at: gone), withSession: Self.sessionID, Self.session, suggest: sync.suggest) == .fileMissing)
        #expect(sync.calls.isEmpty)
    }

    @Test func stoppingItIsPassedOn() async throws {
        let video = try MediaFixtures.video
        let sync = StandInSync(failure: CancellationError())
        await #expect(throws: CancellationError.self) {
            try await ClipLineUp.lineUp(
                Self.clip(at: video), withSession: Self.sessionID, Self.session, suggest: sync.suggest)
        }
    }
}

@Suite("Lining a clip up by its picture's motion (#751)", .serialized, .media)
struct ClipLineUpMotionTests {
    @Test func theMotionOfASyntheticClipFindsWhereItStartsInTheLog() async throws {
        let moving: [ClosedRange<Double>] = [3...5, 9...12, 15...16, 22...23.5]
        let video = try await SyntheticMotionClip.write(duration: 28, moving: moving)
        defer { try? FileManager.default.removeItem(at: video) }
        // The log starts 41.3 s before the video; the camera's clock says another day entirely.
        let session = MotionSyncTests.speedSession(duration: 120, moving: moving, shift: 41.3)
        let id = UUID()
        let clip = ClipRecord(
            path: video.path, byteCount: 1, fingerprint: "x", durationSeconds: 28,
            recordedAt: Date(timeIntervalSince1970: 86_400 * 3), sessionID: id, matchedBy: .byHand)
        #expect(clip.needsLineUp(inSession: id, session))
        let outcome = try await ClipLineUp.lineUp(clip, withSession: id, session)
        guard case .linedUp(let lineUp) = outcome else {
            Issue.record("not lined up: \(outcome)")
            return
        }
        #expect(lineUp.sessionID == id)
        #expect(abs(lineUp.sessionTime - 41.3) < 0.25, "start \(lineUp.sessionTime)")
        var kept = clip
        kept.lineUp = lineUp
        #expect(kept.start(inSession: id, session).map { abs($0 - 41.3) < 0.25 } == true)
    }
}
