import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

@Suite("A clip's recording time in the day file, to the fraction of a second (#971)")
struct ClipRecordedTimeTests {
    static let sessionID = UUID()
    static let began = 1_700_000_000.0
    /// 600 s that began at `began` and a fraction, its seconds counted from there.
    static let session = TelemetrySession(
        info: SessionInfo(sourceFormat: "test", createdAt: Date(timeIntervalSince1970: began + 0.375)),
        channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 600], values: [1, 2])])
    /// The same drive in a log that counts seconds since 1970.
    static let epochSession = TelemetrySession(
        info: SessionInfo(sourceFormat: "test"),
        channels: [
            Channel(
                role: .speed, name: "s", unit: .metersPerSecond, times: [began + 0.375, began + 600.375],
                values: [1, 2])
        ])

    static func clip(at epoch: Double?, clock: String? = "GoPro GPS clock", id: UUID = UUID()) -> ClipRecord {
        ClipRecord(
            id: id, path: "/v/GX010001.MP4", byteCount: 9, fingerprint: "x", durationSeconds: 300,
            recordedAt: epoch.map(Date.init(timeIntervalSince1970:)), clock: clock, hasGPS: true,
            sessionID: sessionID, matchedBy: .clock)
    }

    /// The clip as a build before #971 left it in the day's file.
    static func cutOff(_ clip: ClipRecord) throws -> ClipRecord {
        var json = try #require(
            JSONSerialization.jsonObject(with: Logbook.encoder.encode(clip)) as? [String: Any])
        json["recordedAtSeconds"] = nil
        return try Logbook.decoder.decode(ClipRecord.self, from: JSONSerialization.data(withJSONObject: json))
    }

    static func scratch() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "clip-time-\(UUID().uuidString)"))
    }

    // MARK: - Saved and read back

    @Test func aDaySavedAndReadBackPlacesTheClipWhereItWas() throws {
        let logbook = Self.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        for fraction in [0, 0.001, 0.2, 0.5, 0.734_562, 0.999, 0.999_9] {
            let clip = Self.clip(at: Self.began + 100 + fraction)
            let day = TrackDay(date: Date(timeIntervalSince1970: Self.began), clips: [clip])
            try logbook.saveDay(day)
            let back = try #require(logbook.day(id: day.id)?.clips.first)
            #expect(back == clip, "\(fraction)")
            #expect(!back.hasTimeCutOff)
            for session in [Self.session, Self.epochSession] {
                let before = try #require(clip.start(inSession: Self.sessionID, session))
                let after = try #require(back.start(inSession: Self.sessionID, session))
                #expect(abs(after - before) < 1e-6, "\(fraction)")
            }
            let inSession = try #require(back.start(inSession: Self.sessionID, Self.session))
            #expect(abs(inSession - (100 + fraction - 0.375)) < 1e-5, "\(fraction)")
        }
    }

    @Test func anEarlierBuildStillReadsTheFile() throws {
        let data = try Logbook.encoder.encode(Self.clip(at: Self.began + 0.75))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        // The whole second, in the one form every build's `.iso8601` reads.
        #expect(json["recordedAt"] as? String == "2023-11-14T22:13:20Z")
        #expect(json["recordedAtSeconds"] as? Double == Self.began + 0.75)
        // A clip with no clock has neither.
        let clockless = try Logbook.encoder.encode(Self.clip(at: nil, clock: nil))
        #expect(String(bytes: clockless, encoding: .utf8)?.contains("recordedAt") == false)
    }

    /// The two never disagree without a word: the fraction counts only in the second it is of.
    @Test func aFractionOfAnotherSecondIsLeftOut() throws {
        func read(_ seconds: String) throws -> ClipRecord {
            let json =
                #"{ "path": "/v/a.MP4", "recordedAt": "2023-11-14T22:13:20Z", "recordedAtSeconds": \#(seconds) }"#
            return try Logbook.decoder.decode(ClipRecord.self, from: Data(json.utf8))
        }
        #expect(try read("1700000000.25").recordedAt == Date(timeIntervalSince1970: Self.began + 0.25))
        for other in ["1700000001.25", "1699999999.75", "0", "\"soon\"", "null"] {
            let clip = try read(other)
            #expect(clip.recordedAt == Date(timeIntervalSince1970: Self.began), "\(other)")
            #expect(clip.hasTimeCutOff, "\(other)")
        }
    }

    // MARK: - A day saved before

    /// The shape builds up to v0.42.1 wrote: a clip matched by the clocks, its time cut off.
    @Test func aDaySavedByAnEarlierBuildReadsAndPlacesAsItDid() throws {
        let json = """
            { "id": "\(UUID().uuidString)", "date": "2023-11-14T00:00:00Z",
              "added": "2023-11-14T20:00:00Z", "modified": "2023-11-14T21:00:00Z",
              "clips": [ { "id": "\(UUID().uuidString)", "path": "/v/GX010001.MP4", "byteCount": 9,
                           "fingerprint": "ab", "chapterPaths": [], "durationSeconds": 300,
                           "recordedAt": "2023-11-14T22:15:00Z", "clock": "GoPro GPS clock", "hasGPS": true,
                           "sessionID": "\(Self.sessionID.uuidString)", "matchedBy": "clock" } ] }
            """
        let day = try Logbook.decoder.decode(TrackDay.self, from: Data(json.utf8))
        let clip = try #require(day.clips.first)
        #expect(clip.hasTimeCutOff)
        #expect(clip.start(inSession: Self.sessionID, Self.session) == 100 - 0.375)
        // Saved for another reason before its file could be read, it does not claim to be exact.
        let again = try Logbook.decoder.decode(TrackDay.self, from: Logbook.encoder.encode(day))
        #expect(again.clips.first?.hasTimeCutOff == true)
    }

    @Test func aTimeReadAgainIsKeptOnlyWhenItIsTheSameTime() throws {
        let exact = Self.began + 100.625
        let clock = "GoPro GPS clock"
        let old = try Self.cutOff(Self.clip(at: exact))
        #expect(old.hasTimeCutOff && old.recordedAt == Date(timeIntervalSince1970: Self.began + 100))

        var kept = old
        let took1 = kept.keepTimeReadAgain(Date(timeIntervalSince1970: exact), clock: clock)
        #expect(took1)
        #expect(!kept.hasTimeCutOff && kept.recordedAt == Date(timeIntervalSince1970: exact))
        // Once it is exact, nothing read later changes it.
        let took2 = kept.keepTimeReadAgain(Date(timeIntervalSince1970: exact + 0.125), clock: clock)
        #expect(!took2)

        // Another file in its place, or the time by another clock.
        for other in [exact + 1, exact - 1, exact + 86_400] {
            var clip = old
            let took3 = clip.keepTimeReadAgain(Date(timeIntervalSince1970: other), clock: clock)
            #expect(!took3)
            #expect(clip == old, "\(other)")
        }
        var clip = old
        let took4 = clip.keepTimeReadAgain(Date(timeIntervalSince1970: exact), clock: "file creation time")
        #expect(!took4)
        #expect(clip == old)
        // A clip with no time gets none.
        var clockless = Self.clip(at: nil, clock: nil)
        let took5 = clockless.keepTimeReadAgain(Date(timeIntervalSince1970: exact), clock: clock)
        #expect(!took5)
        #expect(clockless.recordedAt == nil && !clockless.hasTimeCutOff)
    }

    @Test func timesReadAgainAreWrittenWithoutTouchingWhatTheDriverSaid() throws {
        let logbook = Self.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let ids = [UUID(), UUID(), UUID()]
        var clips = try ids.enumerated().map { index, id in
            try Self.cutOff(Self.clip(at: Self.began + 100 * Double(index) + 0.625, id: id))
        }
        // One lined up by hand, one by its sound and movement.
        clips[1].lineUpByHand(at: 42.5)
        clips[2].lineUp = ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 17)
        let modified = Date(timeIntervalSince1970: Self.began + 9_000)
        let day = TrackDay(
            date: Date(timeIntervalSince1970: Self.began), notes: "Dry", clips: clips, added: modified,
            modified: modified)
        let other = TrackDay(date: Date(timeIntervalSince1970: Self.began), clips: [Self.clip(at: Self.began + 0.5)])
        try logbook.saveDay(day, keepingModified: true)
        try logbook.saveDay(other, keepingModified: true)

        let clock = "GoPro GPS clock"
        let times = Dictionary(
            uniqueKeysWithValues: ids.enumerated().map { index, id in
                let time = Date(timeIntervalSince1970: Self.began + 100 * Double(index) + 0.625)
                return (id, Logbook.ClipTime(time: time, clock: clock))
            })
        let written = try logbook.keepClipTimes(times)
        #expect(written.map(\.id) == [day.id], "a day with nothing to put right is not written")
        let back = try #require(logbook.day(id: day.id))
        #expect(back.modified == modified && back.notes == "Dry")
        #expect(back.clips.map(\.recordedAtSeconds) == [0, 100, 200].map { Self.began + $0 + 0.625 })
        #expect(back.clips.map(\.lineUp) == clips.map(\.lineUp), "a line-up is not a time")
        #expect(back.clips[1].start(inSession: Self.sessionID, Self.session) == 42.5)
        // Nothing left to do.
        #expect(try logbook.keepClipTimes(times).isEmpty)
        #expect(try logbook.keepClipTimes([:]).isEmpty)
    }
}
