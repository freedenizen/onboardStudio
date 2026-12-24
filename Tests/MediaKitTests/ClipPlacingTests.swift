import Foundation
import Testing

@testable import Importers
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

    var suggest: ClipPlacing.Suggest {
        { url, _, duration, _, _ in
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
struct ClipPlacingTests {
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
        let outcome = try await ClipPlacing.place(
            Self.clip(at: video), inSession: Self.sessionID, Self.session, suggest: sync.suggest)
        guard case .placed(let place) = outcome else {
            Issue.record("not placed: \(outcome)")
            return
        }
        #expect(place.sessionTime == 1_234.5 && place.match == sync.answer && place.clock == nil)
        #expect(
            place.lineUpToKeep(withSession: Self.sessionID)
                == ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 1_234.5, origin: .soundAndMovement))
        // The recording's first file, for as long as that file runs, as a project matches it.
        #expect(sync.calls.map(\.url) == [video])
        #expect(abs((sync.calls.first?.duration ?? 0) - 3) < 0.1, "\(sync.calls)")
    }

    @Test func aWeakMatchIsNotShownAsIfItWereRight() async throws {
        let video = try MediaFixtures.video
        let weak = StandInSync(answer: StandInSync.suggestion(offset: 50, score: 0.55, prominence: 0.1))
        #expect(
            try await ClipPlacing.place(
                Self.clip(at: video), inSession: Self.sessionID, Self.session, suggest: weak.suggest) == .noMatch)
        let none = StandInSync()
        #expect(
            try await ClipPlacing.place(
                Self.clip(at: video), inSession: Self.sessionID, Self.session, suggest: none.suggest) == .noMatch)
        // A log with nothing to match against, or a video that cannot be read: no match either.
        let unreadable = StandInSync(failure: MotionSync.MotionError.noMotionChannel)
        #expect(
            try await ClipPlacing.place(
                Self.clip(at: video), inSession: Self.sessionID, Self.session, suggest: unreadable.suggest)
                == .noMatch)
    }

    @Test func aClipWhoseFileIsGoneIsNotMatched() async throws {
        let gone = FileManager.default.temporaryDirectory.appending(path: "gone-\(UUID().uuidString).mp4")
        let sync = StandInSync(answer: StandInSync.suggestion(offset: 1, score: 1, prominence: 1))
        #expect(
            try await ClipPlacing.place(
                Self.clip(at: gone), inSession: Self.sessionID, Self.session, suggest: sync.suggest) == .fileMissing)
        #expect(sync.calls.isEmpty)
    }

    @Test func stoppingItIsPassedOn() async throws {
        let video = try MediaFixtures.video
        let sync = StandInSync(failure: CancellationError())
        await #expect(throws: CancellationError.self) {
            try await ClipPlacing.place(
                Self.clip(at: video), inSession: Self.sessionID, Self.session, suggest: sync.suggest)
        }
    }
}

@Suite("Lining a clip up by its picture's motion (#751)", .serialized, .media)
struct ClipPlacingMotionTests {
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
        let outcome = try await ClipPlacing.place(clip, inSession: id, session)
        guard case .placed(let place) = outcome else {
            Issue.record("not lined up: \(outcome)")
            return
        }
        #expect(abs(place.sessionTime - 41.3) < 0.25, "start \(place.sessionTime)")
        #expect(place.match?.isConvincing == true)
        var kept = clip
        kept.lineUp = ClipRecord.LineUp(sessionID: id, sessionTime: place.sessionTime)
        #expect(kept.start(inSession: id, session).map { abs($0 - 41.3) < 0.25 } == true)
    }

    /// #928: the editor's Auto-Sync by Motion goes through the same step, and must keep the sync it
    /// always gave the data, for a video that is trimmed and moved in the project too.
    @Test func theEditorsMotionSyncIsWhatMotionSyncSays() async throws {
        let moving: [ClosedRange<Double>] = [3...5, 9...12, 15...16, 22...23.5]
        let file = try await SyntheticMotionClip.write(duration: 28, moving: moving)
        defer { try? FileManager.default.removeItem(at: file) }
        let session = MotionSyncTests.speedSession(duration: 120, moving: moving, shift: 41.3)
        for video in [SyncSettings(), SyncSettings(startPositionInInput: 2, offsetInProject: 1.5)] {
            let was = try #require(
                try await MotionSync.suggest(video: file, videoSync: video, videoDuration: 28, data: session))
            let place = try #require(
                try await ClipPlacing.byMotion(file: file, duration: 28, session: session, video: video))
            #expect(place.sync == was.sync && place.match == was)
            #expect(place.sessionTime == was.offset)
            // The Logbook's way of saying it is the same place.
            let back = try #require(video.sessionTimeAtFirstFrame(data: place.sync))
            #expect(abs(back - place.sessionTime) < 1e-6)
        }
    }
}

@Suite("One routine places a clip for the Logbook and the editor (#928)")
struct ClipPlacingClockTests {
    static let sessionID = UUID()
    static let fixtures = Bundle.module.resourceURL?.appending(path: "Fixtures") ?? URL(filePath: "/")

    /// A session of 600 s that began at `began`, its seconds counted from there.
    static let began = 1_700_000_000.0
    static let session = TelemetrySession(
        info: SessionInfo(sourceFormat: "test", createdAt: Date(timeIntervalSince1970: began)),
        channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 600], values: [1, 2])])

    static func clip(startingAt second: Double, lasting duration: Double = 60) -> ClipRecord {
        ClipRecord(
            path: "/none/GX010001.MP4", byteCount: 1, fingerprint: "x", durationSeconds: duration,
            recordedAt: Date(timeIntervalSince1970: began + second), clock: "GoPro GPS clock", sessionID: sessionID,
            matchedBy: .byHand)
    }

    /// Never asked: the clocks or the driver decide first.
    static let unasked: ClipPlacing.Suggest = { _, _, _, _, _ in
        Issue.record("the video was read")
        return nil
    }

    @Test func theDriverThenTheClocksComeBeforeTheVideo() async throws {
        var clip = Self.clip(startingAt: 100)
        let byClock = try await ClipPlacing.place(
            clip, inSession: Self.sessionID, Self.session, suggest: Self.unasked)
        guard case .placed(let place) = byClock else {
            Issue.record("not placed: \(byClock)")
            return
        }
        #expect(place.sessionTime == 100 && place.clock == "GoPro GPS clock" && place.isConvincing)
        #expect(place.lineUpToKeep(withSession: Self.sessionID) == nil, "the clip has its clock already")
        clip.lineUpByHand(at: 97.5)
        let byHand = try await ClipPlacing.place(clip, inSession: Self.sessionID, Self.session, suggest: Self.unasked)
        guard case .placed(let hand) = byHand else {
            Issue.record("not placed: \(byHand)")
            return
        }
        #expect(hand.sessionTime == 97.5 && hand.how == .byHand && hand.sync.startPositionInInput == 97.5)
        #expect(hand.lineUpToKeep(withSession: Self.sessionID) == nil, "nor is the driver's made the video's")
    }

    /// What the clocks say here and what `ClipRecord.start` plays the clip by are the same, up to
    /// and including a recording that only touches the session.
    @Test func theClocksSayWhatTheLogbookPlaysTheClipBy() {
        for second in [-200.0, -61, -60, -59.5, 0, 0.25, 300, 600, 600.5, 4_000] {
            let clip = Self.clip(startingAt: second)
            let place = ClipPlacing.byClocks(
                start: (Self.began + second, "clock"), runTime: 60, session: Self.session)
            #expect(place?.sessionTime == clip.start(inSession: Self.sessionID, Self.session), "\(second)")
        }
    }

    /// #971: the day's file kept the clip's time to the second, and the editor reads it from the
    /// clip itself. A day saved and read back gives the place the editor gives.
    @Test func aClipOfASavedDayIsWhereTheEditorPutsIt() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "placing-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        for second in [-12.375, 0.25, 100.734_5, 599.999] {
            let day = TrackDay(date: Date(timeIntervalSince1970: Self.began), clips: [Self.clip(startingAt: second)])
            try logbook.saveDay(day)
            let saved = try #require(logbook.day(id: day.id)?.clips.first)
            let editor = try #require(
                ClipPlacing.byClocks(
                    start: (Self.began + second, "GoPro GPS clock"), runTime: 60, session: Self.session))
            let start = try #require(saved.start(inSession: Self.sessionID, Self.session))
            #expect(abs(start - editor.sessionTime) < 1e-6, "\(second)")
            let synced = try #require(SyncSettings.identity.sessionTimeAtFirstFrame(data: editor.sync))
            #expect(abs(start - synced) < 1e-6, "\(second)")
        }
    }

    /// The editor must go on giving the data the sync it did before #928 for the same files. The
    /// sums it did then are written out here, against every fixture that carries a clock.
    @Test func theEditorsSyncFromTheClocksIsUnchangedOnTheFixtures() throws {
        var clocked = 0
        for name in [
            "racechrono-v3.csv", "racechrono-v2.csv", "session.vbo", "track.gpx", "activity.tcx", "track.nmea",
        ] {
            let session = try FormatDetector.importSession(at: Self.fixtures.appending(path: name))
            guard let range = session.timeRange, let first = session.epoch(forSessionTime: range.lowerBound) else {
                continue
            }
            clocked += 1
            let videos = [
                SyncSettings(), SyncSettings(startPositionInInput: 1.25, offsetInProject: 3, playSpeed: 2),
            ]
            for video in videos {
                for lead in [-1.5, 0, 0.125] {
                    let start = first + lead
                    let place = try #require(
                        ClipPlacing.byClocks(start: (start, "clock"), runTime: 3, session: session, video: video),
                        "\(name) \(lead)")
                    let created = session.info.createdAt?.timeIntervalSince1970 ?? 0
                    let shown = start + video.startPositionInInput
                    let was = SyncSettings(
                        startPositionInInput: session.timesAreEpoch ? shown : shown - created,
                        offsetInProject: video.offsetInProject, playSpeed: video.playSpeed)
                    #expect(place.sync == was, "\(name) \(lead)")
                    let back = try #require(video.sessionTimeAtFirstFrame(data: place.sync))
                    #expect(abs(back - place.sessionTime) < 1e-5, "\(name) \(lead)")
                }
            }
            // Clocks that disagree: no sync from them, and the editor turns to the video.
            #expect(ClipPlacing.byClocks(start: (first - 86_400, "clock"), runTime: 3, session: session) == nil)
        }
        #expect(clocked >= 3, "\(clocked) fixtures carry a clock")
    }
}
