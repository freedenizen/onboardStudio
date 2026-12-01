import Foundation
import Testing

@testable import ProjectModel

@Suite("A clip given to a session by hand, lined up with it (#751)")
struct ClipLineUpRecordTests {
    static let session = UUID()
    /// The session's clock: session second t is 1_000_000 + t on the wall clock; it ran 0–600.
    static let sessionTime: @Sendable (Double) -> Double? = { $0 - 1_000_000 }
    static let range: ClosedRange<Double> = 0...600

    static func clip(recordedAt epoch: Double?, by match: ClipRecord.Match?, duration: Double? = 300) -> ClipRecord {
        ClipRecord(
            path: "/v/GX010001.MP4", byteCount: 1, fingerprint: "x", durationSeconds: duration,
            recordedAt: epoch.map(Date.init(timeIntervalSince1970:)), sessionID: session, matchedBy: match)
    }

    func start(_ clip: ClipRecord) -> Double? {
        clip.start(inSession: Self.session, timeRange: Self.range, sessionTime: Self.sessionTime)
    }

    func needsLineUp(_ clip: ClipRecord) -> Bool {
        clip.needsLineUp(inSession: Self.session, timeRange: Self.range, sessionTime: Self.sessionTime)
    }

    @Test func whereTheLineUpIsKeptRoundTripsInTheDayFile() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "logbook-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var day = TrackDay(date: Date(timeIntervalSince1970: 1_000_000))
        var clip = Self.clip(recordedAt: 1_000_000 - 86_400, by: .byHand)
        clip.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 42.5)
        day.clips = [clip]
        try logbook.saveDay(day)
        let back = try #require(logbook.day(id: day.id))
        #expect(back.clips == [clip])
        #expect(back.clips[0].lineUp == ClipRecord.LineUp(sessionID: Self.session, sessionTime: 42.5))
        #expect(back.clips[0].recordedAt == clip.recordedAt, "the camera's clock is kept as it said")
    }

    @Test func aDayFileFromAnEarlierBuildReadsAsBefore() throws {
        // Written before #751: a clip given by hand, with no line-up.
        let json = """
            { "date": "2026-08-23T07:00:00Z",
              "clips": [ { "path": "/v/GX010001.MP4", "byteCount": 9, "fingerprint": "ab",
                           "durationSeconds": 300, "recordedAt": "2026-08-20T10:00:00Z",
                           "sessionID": "\(Self.session.uuidString)", "matchedBy": "byHand" } ] }
            """
        let day = try Logbook.decoder.decode(TrackDay.self, from: Data(json.utf8))
        let clip = try #require(day.clips.first)
        #expect(clip.lineUp == nil)
        #expect(clip.matchedBy == .byHand && clip.sessionID == Self.session && clip.durationSeconds == 300)
        // A line-up a later build wrote in a shape this one cannot read is left out, not fatal.
        let odd = try Logbook.decoder.decode(
            ClipRecord.self, from: Data("{ \"path\": \"/a.mp4\", \"lineUp\": \"soon\" }".utf8))
        #expect(odd.lineUp == nil)
    }

    @Test func aClockThatPutsTheClipInTheSessionDecides() {
        // Recorded from session second 100, by the clocks: matched by them, or given by hand.
        #expect(start(Self.clip(recordedAt: 1_000_100, by: .clock)) == 100)
        var byHand = Self.clip(recordedAt: 1_000_100, by: .byHand)
        #expect(start(byHand) == 100)
        #expect(!needsLineUp(byHand), "a clip whose clock was right is left as it was")
        // Even with a line-up kept, the clock that is right wins.
        byHand.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 7)
        #expect(start(byHand) == 100)
        // Started before the session and still running into it: it overlaps.
        #expect(start(Self.clip(recordedAt: 1_000_000 - 200, by: .clock)) == -200)
    }

    @Test func aClipGivenByHandIsWhereItWasLinedUp() {
        var clip = Self.clip(recordedAt: 1_000_000 - 3 * 86_400, by: .byHand)
        #expect(start(clip) == nil, "nothing places it yet")
        #expect(needsLineUp(clip))
        clip.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 42)
        #expect(start(clip) == 42)
        #expect(!needsLineUp(clip))
        // Lined up with another session: means nothing to this one.
        clip.lineUp = ClipRecord.LineUp(sessionID: UUID(), sessionTime: 42)
        #expect(start(clip) == nil)
        #expect(needsLineUp(clip))
        // A camera with no clock at all, given by hand, is lined up the same way.
        var clockless = Self.clip(recordedAt: nil, by: .byHand)
        #expect(needsLineUp(clockless))
        clockless.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 3)
        #expect(start(clockless) == 3)
    }

    @Test func aClipMatchedByTheClocksOrNotAtAllIsNeverLinedUp() {
        // Matched by the clocks, or by nothing, its clock outside the session.
        for match: ClipRecord.Match? in [.clock, nil] {
            var clip = Self.clip(recordedAt: 1_000_000 - 86_400, by: match)
            #expect(!needsLineUp(clip))
            clip.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 42)
            #expect(start(clip) == nil)
        }
        // Given by hand to another session: not this one's to line up.
        var elsewhere = Self.clip(recordedAt: nil, by: .byHand)
        elsewhere.sessionID = UUID()
        #expect(!needsLineUp(elsewhere))
    }

    @Test func aSessionWithNoClockPlacesOnlyALinedUpClip() {
        var clip = Self.clip(recordedAt: 1_000_100, by: .byHand)
        let none: (Double) -> Double? = { _ in nil }
        #expect(clip.start(inSession: Self.session, timeRange: Self.range, sessionTime: none) == nil)
        #expect(clip.needsLineUp(inSession: Self.session, timeRange: Self.range, sessionTime: none))
        clip.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 12)
        #expect(clip.start(inSession: Self.session, timeRange: Self.range, sessionTime: none) == 12)
    }

    /// #757: a recording put on a day its clock did not say goes with the day's one session with no
    /// clip; the day's only session takes a clip whatever its clock says. Neither clock places it,
    /// so it is lined up by its video, as a clip given by hand is — one rule for all three.
    @Test func aClipMatchedWithoutTheClocksIsLinedUpLikeOneGivenByHand() {
        for match: ClipRecord.Match in [.onlySessionWithoutClip, .onlySessionThatDay, .byHand] {
            var clip = Self.clip(recordedAt: 1_000_000 - 3 * 86_400, by: match)
            #expect(clip.isMatchedWithoutClock)
            #expect(start(clip) == nil && needsLineUp(clip), "\(match)")
            clip.lineUp = ClipRecord.LineUp(sessionID: Self.session, sessionTime: 42)
            #expect(start(clip) == 42 && !needsLineUp(clip), "\(match)")
            // A clock that puts it in the session still wins.
            #expect(start(Self.clip(recordedAt: 1_000_100, by: match)) == 100)
            #expect(!needsLineUp(Self.clip(recordedAt: 1_000_100, by: match)))
        }
        #expect(!Self.clip(recordedAt: nil, by: .clock).isMatchedWithoutClock)
        #expect(!Self.clip(recordedAt: nil, by: nil).isMatchedWithoutClock)
    }
}
