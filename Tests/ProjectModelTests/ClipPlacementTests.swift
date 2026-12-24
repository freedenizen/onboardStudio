import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

@Suite("A clip's place against its session, set by hand and said in words (#928)")
struct ClipPlacementTests {
    static let sessionID = UUID()
    static let began = 1_000_000.0
    static let session = TelemetrySession(
        info: SessionInfo(sourceFormat: "test", createdAt: Date(timeIntervalSince1970: began)),
        channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 600], values: [1, 2])])

    /// A clip that began at `second` of the session by its clock; days before it when `nil`.
    static func clip(at second: Double?, by match: ClipRecord.Match = .clock, lineUp: ClipRecord.LineUp? = nil)
        -> ClipRecord
    {
        ClipRecord(
            path: "/v/GX010001.MP4", byteCount: 9, fingerprint: "x", durationSeconds: 300,
            recordedAt: Date(timeIntervalSince1970: began + (second ?? -3 * 86_400)), clock: "GoPro GPS clock",
            hasGPS: true, sessionID: sessionID, matchedBy: match, lineUp: lineUp)
    }

    static func entry(path: String = "/d/log.csv", byteCount: Int = 1) -> LogbookEntry {
        LogbookEntry(
            id: sessionID, file: .init(path: path, contentHash: "h", byteCount: byteCount, importerID: "x"),
            date: Date(timeIntervalSince1970: began), car: "", durationSeconds: 600)
    }

    func start(_ clip: ClipRecord) -> Double? { clip.start(inSession: Self.sessionID, Self.session) }

    // MARK: - The order

    @Test func aLineUpSetByHandBeatsTheClock() {
        // Matched by the clocks, or given by hand: the driver's word is the last.
        for match: ClipRecord.Match in [.clock, .byHand, .onlySessionThatDay] {
            var clip = Self.clip(at: 100, by: match)
            #expect(start(clip) == 100)
            let clipChanged = clip.lineUpByHand(at: 97.5)
            #expect(clipChanged)
            #expect(start(clip) == 97.5, "\(match)")
            #expect(clip.recordedAt == Date(timeIntervalSince1970: Self.began + 100), "the clock is kept")
            let cleared = clip.clearLineUpByHand()
            #expect(cleared)
            #expect(start(clip) == 100)
        }
        // For the session it was set against and no other.
        var clip = Self.clip(at: 100)
        clip.lineUp = ClipRecord.LineUp(sessionID: UUID(), sessionTime: 5, origin: .byHand)
        #expect(start(clip) == 100)
        // One that nothing else places needs no line-up from its video any more.
        var lost = Self.clip(at: nil, by: .byHand)
        #expect(lost.needsLineUp(inSession: Self.sessionID, Self.session))
        lost.lineUpByHand(at: -4)
        #expect(start(lost) == -4 && !lost.needsLineUp(inSession: Self.sessionID, Self.session))
    }

    @Test func onlyAClipWithASessionIsLinedUpByHand() {
        var clip = Self.clip(at: 100)
        clip.sessionID = nil
        let clipChanged = clip.lineUpByHand(at: 5)
        #expect(!clipChanged && clip.lineUp == nil)
        var other = Self.clip(at: 100)
        let otherChanged = other.lineUpByHand(at: .nan)
        #expect(!otherChanged && other.lineUp == nil)
        // Clearing is of the driver's line-up, never of one worked out from the video.
        let automatic = ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 42)
        var matched = Self.clip(at: nil, by: .byHand, lineUp: automatic)
        let matchedChanged = matched.clearLineUpByHand()
        #expect(!matchedChanged && matched.lineUp == automatic)
    }

    @Test func givenToAnotherSessionItsLineUpIsForgotten() {
        var clip = Self.clip(at: 100)
        clip.lineUpByHand(at: 97.5)
        clip.assign(toSession: Self.sessionID)
        #expect(clip.lineUp?.sessionTime == 97.5, "the session it has")
        let other = UUID()
        clip.assign(toSession: other)
        #expect(clip.sessionID == other && clip.matchedBy == .byHand && clip.lineUp == nil)
        clip.lineUpByHand(at: 3)
        clip.assign(toSession: nil)
        #expect(clip.sessionID == nil && clip.matchedBy == nil && clip.lineUp == nil)
    }

    // MARK: - The file

    /// The shape builds from #751 to #928 wrote: a line-up with no origin, worked out from the video.
    @Test func aDaySavedByAnEarlierBuildReadsAndPlacesAsBefore() throws {
        func day(recordedAt: String) -> Data {
            Data(
                """
                { "date": "1970-01-12T00:00:00Z",
                  "clips": [ { "path": "/v/GX010001.MP4", "byteCount": 9, "fingerprint": "ab",
                               "durationSeconds": 300, "recordedAt": "\(recordedAt)", "matchedBy": "byHand",
                               "sessionID": "\(Self.sessionID.uuidString)",
                               "lineUp": { "sessionID": "\(Self.sessionID.uuidString)", "sessionTime": 42.5 } } ] }
                """.utf8)
        }
        let wrongClock = try Logbook.decoder.decode(TrackDay.self, from: day(recordedAt: "1970-01-01T00:00:00Z"))
        let clip = try #require(wrongClock.clips.first)
        #expect(clip.lineUp?.origin == .soundAndMovement)
        #expect(start(clip) == 42.5)
        // Its clock right, that decided, and does still. 1970-01-12T13:48:20Z is 1,000,100.
        let rightClock = try Logbook.decoder.decode(TrackDay.self, from: day(recordedAt: "1970-01-12T13:48:20Z"))
        #expect(rightClock.clips.first.flatMap(start) == 100)
        // Written again it has the shape it had.
        let written = try #require(String(bytes: Logbook.encoder.encode(wrongClock), encoding: .utf8))
        #expect(!written.contains("origin"))
    }

    @Test func aLineUpSetByHandIsKeptInTheDayFile() throws {
        var clip = Self.clip(at: 100)
        clip.lineUpByHand(at: 97.5)
        let back = try Logbook.decoder.decode(ClipRecord.self, from: Logbook.encoder.encode(clip))
        #expect(back == clip && back.lineUp?.origin == .byHand)
        // One from a build that knows more ways is a line-up still.
        let json = #"{ "sessionID": "\#(Self.sessionID.uuidString)", "sessionTime": 1, "origin": "byMagic" }"#
        let odd = try Logbook.decoder.decode(ClipRecord.LineUp.self, from: Data(json.utf8))
        #expect(odd.origin == .soundAndMovement && odd.sessionTime == 1)
    }

    // MARK: - Said in words

    @Test func howAClipIsPlacedIsWhatPlacesIt() {
        let automatic = ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 42)
        let byHand = ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 42, origin: .byHand)
        let cases: [(ClipRecord, ClipRecord.Placement)] = [
            (Self.clip(at: 100), .byClock("GoPro GPS clock")),
            (Self.clip(at: 100, by: .byHand, lineUp: automatic), .byClock("GoPro GPS clock")),
            (Self.clip(at: nil, by: .byHand, lineUp: automatic), .bySoundAndMovement),
            (Self.clip(at: 100, lineUp: byHand), .byHand),
            (Self.clip(at: nil, by: .byHand), .notLinedUp),
        ]
        for (clip, placement) in cases {
            // The same from the log as read and from what the logbook keeps of it.
            #expect(clip.placement(in: Self.entry(), Self.session) == placement)
            #expect(clip.placement(in: Self.entry()) == placement)
            #expect((start(clip) == nil) == (placement == .notLinedUp))
        }
        #expect(ClipRecord.Placement.byClock("GoPro GPS clock").phrase.contains("(GoPro GPS clock)"))
        #expect(ClipRecord.Placement.byClock("file date").phrase.contains("the file's date"))
        #expect(ClipRecord.Placement.byHand.phrase == "lined up by hand")
    }

    @Test func aRecordingThatIsItsOwnSessionHasNothingToLineUp() {
        let clip = Self.clip(at: 0)
        #expect(clip.placement(in: Self.entry(path: "/v/GX010001.MP4")) == .ownSession)
        // Moved since: known by its name and length.
        #expect(clip.placement(in: Self.entry(path: "/moved/GX010001.MP4", byteCount: 9)) == .ownSession)
        #expect(clip.placement(in: Self.entry(path: "/moved/GX010001.MP4", byteCount: 8)) != .ownSession)
        // Another recording of that session does have a place.
        #expect(clip.placement(in: Self.entry(path: "/v/GX010002.MP4", byteCount: 9)) != .ownSession)
    }

    // MARK: - The Logbook's edits

    @Test func aLineUpIsSetNudgedAndClearedEachAStepThatCanBeTakenBack() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "placement-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try logbook.save(Self.entry())
        var day = TrackDay(date: Date(timeIntervalSince1970: Self.began))
        let clip = Self.clip(at: 100)
        day.clips = [clip]
        try logbook.saveDay(day)
        func kept() -> ClipRecord? { logbook.day(id: day.id)?.clips.first }

        // From where the clock has it.
        let before = logbook.snapshot()
        #expect(try logbook.nudgeLineUp(ofClip: clip.id, by: -0.5, in: Self.session))
        #expect(kept().flatMap(start) == 99.5 && kept()?.lineUp?.origin == .byHand)
        let nudge = LogbookChange(from: before, to: logbook.snapshot())
        #expect(nudge.clipsPlacedAnew == [clip.id: [Self.sessionID]])
        #expect(try logbook.nudgeLineUp(ofClip: clip.id, by: -0.5, in: Self.session))
        #expect(kept().flatMap(start) == 99)
        #expect(try logbook.setLineUp(ofClip: clip.id, to: 250))
        #expect(kept().flatMap(start) == 250)
        // One worked out from the video never takes the driver's place.
        let automatic = ClipRecord.LineUp(sessionID: Self.sessionID, sessionTime: 7)
        #expect(try !logbook.keepLineUp(automatic, ofClip: clip.id))
        #expect(try logbook.clearLineUp(ofClip: clip.id))
        #expect(kept() == clip)
        #expect(try !logbook.clearLineUp(ofClip: clip.id), "nothing left to clear")

        try logbook.apply(nudge)
        #expect(kept().flatMap(start) == 99.5)
        try logbook.apply(nudge.reversed)
        #expect(kept() == clip)
        #expect(try !logbook.setLineUp(ofClip: UUID(), to: 1), "no such clip")
        // The notes of a day move no clip.
        day.notes = "Wet"
        let noted = LogbookChange(from: before, to: .init(entries: before.entries, days: [day], cars: before.cars))
        #expect(!noted.isEmpty && noted.clipsPlacedAnew.isEmpty)
    }

    @Test func aClipNothingPlacesOrThatIsItsOwnSessionIsNotNudged() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "placement-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var day = TrackDay(date: Date(timeIntervalSince1970: Self.began))
        let lost = Self.clip(at: nil, by: .byHand)
        day.clips = [lost]
        try logbook.saveDay(day)
        try logbook.save(Self.entry())
        #expect(try !logbook.nudgeLineUp(ofClip: lost.id, by: 1, in: Self.session))
        #expect(try logbook.keepLineUp(.init(sessionID: Self.sessionID, sessionTime: 7), ofClip: lost.id))
        #expect(try logbook.nudgeLineUp(ofClip: lost.id, by: 1, in: Self.session))
        #expect(logbook.day(id: day.id)?.clips.first.flatMap(start) == 8)
        try logbook.save(Self.entry(path: "/v/GX010001.MP4"))
        #expect(try !logbook.setLineUp(ofClip: lost.id, to: 1), "its own data")
    }

    // MARK: - The editor's way of saying it

    @Test func theEditorsSyncsAndTheSessionSecondAreTwoWaysOfSayingOneThing() throws {
        let videos = [
            SyncSettings(), SyncSettings(startPositionInInput: 30, offsetInProject: 2),
            SyncSettings(startPositionInInput: 4, offsetInProject: -1.5, playSpeed: 2),
        ]
        for video in videos {
            let data = video.syncOfData(whereFirstFrameIsAt: 41.25)
            #expect(video.sessionTimeAtFirstFrame(data: data) == 41.25)
            // At any moment of the project the data is 41.25 s on from the video.
            for time in [0.0, 7, 100] {
                #expect(
                    abs(data.inputTime(forProjectTime: time) - video.inputTime(forProjectTime: time) - 41.25) < 1e-9)
            }
        }
        // Lined up by moving the data along the timeline rather than into its file: the same place.
        let video = SyncSettings(startPositionInInput: 4, offsetInProject: 10, playSpeed: 2)
        let moved = SyncSettings(startPositionInInput: 0, offsetInProject: 3, playSpeed: 2)
        let first = try #require(video.sessionTimeAtFirstFrame(data: moved))
        #expect(first == 10)
        #expect(moved.inputTime(forProjectTime: 20) - video.inputTime(forProjectTime: 20) == first)
        // At two speeds they pass each other.
        #expect(video.sessionTimeAtFirstFrame(data: SyncSettings()) == nil)
    }
}
