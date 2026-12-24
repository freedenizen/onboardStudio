import Foundation
import Testing

@testable import Importers
@testable import MediaKit
@testable import ProjectModel
@testable import TelemetryKit

/// What the Logbook says of the clips a video follows (#930).
@Suite("Following the Logbook's line-up (#930)")
struct LogbookFollowingTests {
    static let sessionID = UUID()
    static let began = 1_700_000_000.0

    static func session(
        from start: Double = 0, lasting length: Double = 600, date: Double? = began, laps: [Double] = []
    ) -> TelemetrySession {
        let times = Array(stride(from: start, through: start + length, by: 1))
        var info = SessionInfo(sourceFormat: "test")
        info.createdAt = date.map(Date.init(timeIntervalSince1970:))
        return TelemetrySession(
            info: info,
            channels: [
                Channel(
                    role: .speed, name: "Speed", unit: .metersPerSecond, times: times, values: times.map { _ in 10 })
            ],
            laps: zip(laps, laps.dropFirst()).enumerated().map { index, lap in
                Lap(number: index + 1, start: lap.0, end: lap.1, isComplete: true)
            })
    }

    static func entry() -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/tmp/session.csv", contentHash: "abc", byteCount: 10, importerID: "x"), car: "")
        entry.id = sessionID
        entry.date = Date(timeIntervalSince1970: began)
        return entry
    }

    static func clip(
        _ id: UUID = UUID(), session: UUID? = sessionID, startedAt: Double? = nil, lineUp: Double? = nil
    ) -> ClipRecord {
        ClipRecord(
            id: id, path: "/tmp/\(id).mp4", byteCount: 1, fingerprint: "x", durationSeconds: 60,
            recordedAt: startedAt.map(Date.init(timeIntervalSince1970:)), clock: "GoPro GPS clock",
            sessionID: session, matchedBy: startedAt == nil ? .byHand : .clock,
            lineUp: lineUp.map { ClipRecord.LineUp(sessionID: sessionID, sessionTime: $0, origin: .byHand) })
    }

    @Test func eachClipStandsAsTheLogbookHasIt() {
        let clock = Self.clip(startedAt: Self.began + 90.25)
        let byHand = Self.clip(startedAt: Self.began + 90, lineUp: 100.5)
        let not = Self.clip()
        let elsewhere = Self.clip(session: UUID(), startedAt: Self.began)
        let gone = UUID()
        let read = LogbookFollowing(
            links: [clock.id, byHand.id, not.id, elsewhere.id, gone], records: [clock, byHand, not, elsewhere],
            entry: Self.entry(), session: Self.session())
        #expect(read.standings[clock.id] == .linedUp(at: 90.25, by: .byClock("GoPro GPS clock")))
        #expect(read.standings[byHand.id] == .linedUp(at: 100.5, by: .byHand))
        #expect(read.standings[not.id] == .notLinedUp)
        #expect(read.standings[elsewhere.id] == .withAnotherSession)
        #expect(read.standings[gone] == .notInLogbook)
        #expect(read.lineUps == [clock.id: 90.25, byHand.id: 100.5])
    }

    /// A video keeps the sync it has for a clip the Logbook cannot place.
    @Test func whatTheLogbookCannotSayChangesNothing() {
        let link = LogbookClipLink(clipID: UUID(), sessionID: Self.sessionID)
        var project = Project(inputs: [
            Self.input("clip", link), Self.data(SyncSettings(startPositionInInput: 42)),
        ])
        let before = project
        let read = LogbookFollowing(links: [link.clipID], records: [], entry: Self.entry(), session: Self.session())
        #expect(project.follow(Self.sessionID, lineUps: read.lineUps).isEmpty && project == before)
    }

    /// The time a build before #971 cut off to the second is read again: the clip has moved, and a video
    /// that follows it moves with it, once.
    @Test func aTimeReadAgainIsAMoveLikeAnyOther() throws {
        let id = UUID()
        let link = LogbookClipLink(clipID: id, sessionID: Self.sessionID)
        var project = Project(inputs: [Self.input("clip", link), Self.data()])
        func lineUps(startedAt time: Double) -> [UUID: Double] {
            LogbookFollowing(
                links: [id], records: [Self.clip(id, startedAt: time)], entry: Self.entry(), session: Self.session()
            ).lineUps
        }
        project.follow(Self.sessionID, lineUps: lineUps(startedAt: Self.began + 90))
        let read = lineUps(startedAt: Self.began + 90.75)
        let change = try #require(project.follow(Self.sessionID, lineUps: read).first)
        #expect(abs(change.seconds - 0.75) < 1e-6)
        #expect(
            FollowingWording.moved([FollowingWording.Move(clip: "clip", seconds: change.seconds)])
                == "This video followed the Logbook's line-up: “clip” starts 0.75 s later in its session than it did "
                + "here.")
        // Opened a second time, with nothing new in the Logbook, the file is left as it is.
        let saved = try Project.decode(project.encoded())
        var opened = saved
        #expect(opened.follow(Self.sessionID, lineUps: read).isEmpty && opened == saved)
    }

    @Test func dataThatIsWhereItWasAddedIsLinedUpWithNothing() {
        let range = 1000.0...1600
        #expect(!LogbookFollowing.runs(from: 0, for: 60, during: range))
        #expect(!LogbookFollowing.runs(from: 1600, for: 60, during: range))
        #expect(LogbookFollowing.runs(from: 990, for: 60, during: range), "the camera started first")
    }

    // MARK: - Another export of the drive

    @Test func clockTimeIsTheSameInEveryExport() {
        let one = Self.session(from: Self.began, date: nil)
        let other = Self.session(from: Self.began + 3, date: nil)
        #expect(LogbookFollowing.second(Self.began + 50, of: one, in: other) == Self.began + 50)
    }

    @Test func otherSecondsAreToldByTheLaps() throws {
        let one = Self.session(from: Self.began, date: nil, laps: [100, 190, 281].map { Self.began + $0 })
        let other = Self.session(lasting: 590, laps: [95, 185, 276])
        let second = try #require(LogbookFollowing.second(Self.began + 50, of: one, in: other))
        #expect(abs(second - 45) < 1e-6)
        // Laps that do not agree, or none, tell nothing; the date in a header is not trusted.
        #expect(LogbookFollowing.second(50, of: Self.session(lasting: 590), in: Self.session()) == nil)
        let clip = Self.clip(lineUp: 50)
        let read = LogbookFollowing(
            links: [clip.id], records: [clip], entry: Self.entry(), session: Self.session(),
            projectData: Self.session(lasting: 590))
        #expect(read.standings[clip.id] == .countsOtherSeconds && read.lineUps.isEmpty)
        // The same drive copied elsewhere counts alike.
        #expect(LogbookFollowing.second(50, of: Self.session(), in: Self.session()) == 50)
    }

    // MARK: - Fixtures of a project

    static func input(_ label: String, _ link: LogbookClipLink?) -> Input {
        var input = Input(
            label: label, source: MediaReference(path: "\(label).mp4"), kind: .video(VideoInputSettings()))
        input.logbookClip = link
        return input
    }

    static func data(_ sync: SyncSettings = .identity) -> Input {
        var settings = DataInputSettings()
        settings.logbookEntryID = sessionID
        return Input(label: "data", source: MediaReference(path: "log.csv"), kind: .data(settings), sync: sync)
    }
}

/// A clip added by hand beside a session's data (#930).
@Suite("A clip added by hand and the Logbook (#930)")
struct ClipEnrolmentTests {
    static let entry = LogbookFollowingTests.entry()

    static func suggest(_ score: Double) -> ClipPlacing.Suggest {
        { _, _, _, _, _ in
            MotionSync.Suggestion(
                sync: SyncSettings(startPositionInInput: 33), offset: 33, score: score, prominence: 0.1,
                channel: "speed", source: "audio loudness")
        }
    }

    @Test func aConvincingMatchPutsItInTheSession() async throws {
        let video = try MediaFixtures.video
        let clip = try #require(
            try await ProjectLogbook.placing(
                video, chapters: [], inSession: Self.entry, LogbookFollowingTests.session(date: nil),
                suggest: Self.suggest(0.9)))
        #expect(clip.sessionID == Self.entry.id && clip.matchedBy == .byHand)
        #expect(clip.lineUp?.sessionTime == 33 && clip.lineUp?.origin == .soundAndMovement)
        #expect(clip.clock != ClipRecord.Placement.fileDate, "a file's date is no clock")
    }

    @Test func aWeakMatchLeavesItWithTheVideo() async throws {
        let video = try MediaFixtures.video
        let session = LogbookFollowingTests.session(date: nil)
        #expect(
            try await ProjectLogbook.placing(
                video, chapters: [], inSession: Self.entry, session, suggest: Self.suggest(0.3)) == nil)
        // A match made already is not made again.
        #expect(
            try await ProjectLogbook.placing(
                video, chapters: [], inSession: Self.entry, session, known: .noMatch, suggest: Self.suggest(0.9))
                == nil)
    }

    /// The date of the file itself puts an intro made on the day in the session: it does not count.
    @Test func theFilesOwnDateIsNotBelieved() async throws {
        let source = try MediaFixtures.video
        let read = try await ClipMatcher.record(source, chapters: [])
        // The fixture keeps no camera's clock; one that did would show nothing here.
        try #require(read.clock == ClipRecord.Placement.fileDate)
        let written = try #require(read.recordedAt)
        let session = LogbookFollowingTests.session(date: written.timeIntervalSince1970 - 100)
        var dated = read
        dated.sessionID = Self.entry.id
        dated.matchedBy = .clock
        #expect(dated.start(inSession: Self.entry.id, session) != nil, "believed, it would put the clip there")
        #expect(
            try await ProjectLogbook.placing(
                source, chapters: [], inSession: Self.entry, session, suggest: Self.suggest(0.3)) == nil)
    }

    /// A camera whose clock was wrong had it filed on another day, where its session would not show it.
    @Test func aClipOfNoSessionIsMovedToItsSessionsDay() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let logbook = Logbook(directory: folder)
        let (entry, day) = try Self.entered(in: logbook)
        var elsewhere = TrackDay(date: day.date.addingTimeInterval(-40 * 86_400))
        var kept = LogbookFollowingTests.clip(session: nil)
        kept.matchedBy = nil
        elsewhere.clips = [LogbookFollowingTests.clip(session: nil), kept]
        try logbook.saveDay(elsewhere)
        var placed = kept
        placed.id = UUID()
        placed.assign(toSession: entry.id)
        placed.lineUp = ClipRecord.LineUp(sessionID: entry.id, sessionTime: 33, origin: .soundAndMovement)
        let given = try #require(try ProjectLogbook.enter(clip: placed, into: logbook))
        #expect(given.id == kept.id && given.lineUp?.sessionTime == 33)
        #expect(logbook.day(id: day.id)?.clips == [given])
        #expect(logbook.day(id: elsewhere.id)?.clips.map(\.id) == [elsewhere.clips[0].id])
    }

    @Test func theLogbookTakesAVideosLineUpWholeOrNotAtAll() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let logbook = Logbook(directory: folder)
        var (entry, day) = try Self.entered(in: logbook)
        day.clips = [LogbookFollowingTests.clip(lineUp: 1), LogbookFollowingTests.clip()]
        try logbook.saveDay(day)
        let ids = day.clips.map(\.id)
        func times() -> [Double?] { logbook.day(id: day.id)?.clips.map { $0.lineUp?.sessionTime } ?? [] }
        #expect(try !logbook.keepLineUps([ids[0]: 5, UUID(): 6], ofSession: entry.id), "one was removed")
        #expect(try !logbook.keepLineUps([ids[0]: 5], ofSession: UUID()))
        #expect(times() == [1, nil])
        #expect(try logbook.keepLineUps([ids[0]: 5, ids[1]: 6], ofSession: entry.id))
        #expect(times() == [5, 6])
        #expect(logbook.day(id: day.id)?.clips.allSatisfy { $0.lineUp?.origin == .byHand } == true)
    }

    private static func entered(in logbook: Logbook) throws -> (LogbookEntry, TrackDay) {
        var entry = entry
        let day = TrackDay(date: TrackDay.startOfDay(Date(timeIntervalSince1970: LogbookFollowingTests.began)))
        entry.trackDayID = day.id
        try logbook.saveDay(day)
        try logbook.save(entry)
        return (entry, day)
    }

    @Test func itIsEnteredOnTheSessionsDayOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let logbook = Logbook(directory: folder)
        var entry = Self.entry
        let day = TrackDay(date: TrackDay.startOfDay(Date(timeIntervalSince1970: LogbookFollowingTests.began)))
        entry.trackDayID = day.id
        try logbook.saveDay(day)
        try logbook.save(entry)
        let clip = LogbookFollowingTests.clip(lineUp: 33)
        #expect(try ProjectLogbook.enter(clip: clip, into: logbook)?.id == clip.id)
        // Added to another video of the session: the clip the Logbook has.
        var again = clip
        again.id = UUID()
        #expect(try ProjectLogbook.enter(clip: again, into: logbook)?.id == clip.id)
        #expect(logbook.day(id: day.id)?.clips.map(\.id) == [clip.id])
        // Given to another session since: what was said there stands.
        try logbook.updateClip(clip.id) {
            $0.assign(toSession: UUID())
            return true
        }
        #expect(try ProjectLogbook.enter(clip: again, into: logbook) == nil)
        // Given to none, it is this session's now.
        try logbook.updateClip(clip.id) {
            $0.assign(toSession: nil)
            return true
        }
        let given = try #require(try ProjectLogbook.enter(clip: again, into: logbook))
        #expect(given.id == clip.id && given.sessionID == entry.id && given.lineUp?.sessionTime == 33)
        #expect(logbook.day(id: day.id)?.clips.first?.sessionID == entry.id)
    }

    @Test func aClipIsKnownByItsPathOrItsBytes() throws {
        let video = try MediaFixtures.video
        var moved = LogbookFollowingTests.clip()
        moved.fingerprint = try ClipMatcher.fingerprint(of: video).hex
        var there = LogbookFollowingTests.clip()
        there.path = video.standardizedFileURL.path
        var day = TrackDay(date: TrackDay.startOfDay(Date()))
        #expect(ProjectLogbook.clip(at: video, in: [day]) == nil)
        day.clips = [moved]
        #expect(ProjectLogbook.clip(at: video, in: [day])?.id == moved.id)
        day.clips = [moved, there]
        #expect(ProjectLogbook.clip(at: video, in: [day])?.id == there.id)
    }
}
