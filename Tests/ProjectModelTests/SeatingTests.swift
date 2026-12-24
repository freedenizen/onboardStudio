import Foundation
import Testing

@testable import ProjectModel

/// Everything of a session kept in step from one clip's place and the Logbook's line-up (#930).
@Suite("Seating a session in a project (#930)")
struct SeatingTests {
    static let session = UUID()
    static let front = UUID()
    static let rear = UUID()

    static func clip(_ id: UUID, _ name: String, _ sync: SyncSettings = .identity, trim: TrimRange = .none) -> Input {
        var settings = VideoInputSettings(trim: trim)
        settings.logbookClip = LogbookClipLink(clipID: id, sessionID: session)
        return Input(label: name, source: MediaReference(path: "\(name).mp4"), kind: .video(settings), sync: sync)
    }

    static func data(
        _ name: String = "log", entry: UUID? = session, joined: UUID? = nil, _ sync: SyncSettings = .identity
    ) -> Input {
        var settings = DataInputSettings()
        settings.logbookEntryID = entry
        settings.joinedLogbookEntryID = joined
        return Input(label: name, source: MediaReference(path: "\(name).csv"), kind: .data(settings), sync: sync)
    }

    /// Two cameras and their data, seated: the front one begins 100 s into the session, the rear 107.5 s.
    static let lineUps = [front: 100.0, rear: 107.5]
    static func seated(_ further: [Input] = []) -> Project {
        var project = Project(inputs: [clip(front, "front"), clip(rear, "rear"), data()] + further)
        project.follow(session, lineUps: lineUps)
        return project
    }

    /// The session second each clip's picture and the data show at `time`.
    static func shown(_ project: Project, at time: Double, lineUps: [UUID: Double] = lineUps) -> [Double] {
        project.inputs.compactMap { input in
            if let link = input.logbookClip {
                return lineUps[link.clipID].map { $0 + input.playedSync.inputTime(forProjectTime: time) }
            }
            return input.dataSettings?.logbookEntryID == session ? input.sync.inputTime(forProjectTime: time) : nil
        }
    }

    static func expectInStep(
        _ project: Project, lineUps: [UUID: Double] = lineUps, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for time in [0.0, 12.5, 300] {
            let shown = shown(project, at: time, lineUps: lineUps)
            #expect(shown.count == project.clips(following: session).count + 1, sourceLocation: sourceLocation)
            for second in shown {
                #expect(abs(second - shown[0]) < 1e-3, "\(shown) at \(time)", sourceLocation: sourceLocation)
            }
        }
    }

    // MARK: - Taking the line-up

    @Test func theFirstClipStaysAndTheRestTakesItsPlace() {
        let project = Self.seated()
        #expect(project.inputs[0].sync == .identity)
        #expect(project.inputs[1].sync == SyncSettings(offsetInProject: 7.5))
        #expect(project.inputs[2].sync == SyncSettings(startPositionInInput: 100))
        #expect(project.lineUps(ofSession: Self.session) == Self.lineUps)
    }

    @Test func followingTwiceChangesNothing() {
        var project = Self.seated()
        project.inputs[0].sync = SyncSettings(startPositionInInput: 1.0 / 3, offsetInProject: 0.1, playSpeed: 1.1)
        project.follow(Self.session, lineUps: Self.lineUps)
        let once = project
        #expect(project.follow(Self.session, lineUps: Self.lineUps).isEmpty)
        #expect(project == once)
    }

    /// A clock time counted from 1970 loses a fraction of a microsecond on the way: nothing to save.
    @Test func whatTheConversionLosesIsNoChange() {
        let epoch = 1_767_150_797.123
        let lineUps = [Self.front: epoch, Self.rear: epoch + 7.456]
        var project = Self.seated()
        project.follow(Self.session, lineUps: lineUps)
        let once = project
        let back = project.lineUps(ofSession: Self.session)
        #expect(project.follow(Self.session, lineUps: back).isEmpty && project == once)
        #expect(project.follow(Self.session, lineUps: lineUps.mapValues { $0 + 5e-5 }).isEmpty && project == once)
    }

    @Test func aNudgeOfTheFirstClipMovesTheOthersAndSaysHowFar() {
        var project = Self.seated()
        let nudged = [Self.front: 100.4, Self.rear: 107.5]
        let changes = project.follow(Self.session, lineUps: nudged)
        #expect(changes.map(\.input) == [project.inputs[0].id])
        #expect(abs((changes.first?.seconds ?? 0) - 0.4) < 1e-6)
        #expect(project.inputs[0].sync == .identity, "what is placed in project time keeps its picture")
        Self.expectInStep(project, lineUps: nudged)
    }

    @Test func aNudgeOfTheOtherCameraMovesItAlone() {
        var project = Self.seated()
        let before = project
        let nudged = [Self.front: 100.0, Self.rear: 107]
        let changes = project.follow(Self.session, lineUps: nudged)
        #expect(changes == [LineUpChange(input: project.inputs[1].id, seconds: -0.5)])
        #expect(project.inputs[0] == before.inputs[0] && project.inputs[2] == before.inputs[2])
        #expect(project.inputs[1].sync.offsetInProject == 7)
    }

    /// A clip nothing has lined up yet stays where it is, and nothing waits for it.
    @Test func aClipNotLinedUpIsLeftAlone() {
        var project = Project(
            inputs: [Self.clip(Self.front, "front"), Self.clip(Self.rear, "rear"), Self.data()])
        project.follow(Self.session, lineUps: [Self.rear: 107.5])
        #expect(project.inputs[0].sync == .identity && project.inputs[1].sync == .identity)
        #expect(project.inputs[2].sync.startPositionInInput == 107.5)
        let before = project
        #expect(project.follow(Self.session, lineUps: [:]).isEmpty && project == before)
    }

    // MARK: - Moving a clip

    @Test func draggingEitherCameraMovesBothAndTheData() {
        for dragged in [0, 1] {
            var project = Self.seated()
            var sync = project.inputs[dragged].sync
            sync.offsetInProject += 20
            project.seat(around: project.inputs[dragged].id, at: sync, lineUps: Self.lineUps)
            #expect(project.inputs[0].sync.offsetInProject == 20 && project.inputs[1].sync.offsetInProject == 27.5)
            Self.expectInStep(project)
        }
    }

    /// Without the Logbook: the line-up is read back from the file's own syncs.
    @Test func aMoveNeedsNoLogbook() {
        var project = Self.seated()
        let kept = project.lineUps(ofSession: Self.session)
        project.seat(around: project.inputs[1].id, at: SyncSettings(offsetInProject: 40), lineUps: kept)
        #expect(project.inputs[0].sync.offsetInProject == 32.5)
        Self.expectInStep(project)
    }

    @Test func aHeadTrimMovesNothingElse() {
        var project = Self.seated()
        let before = project
        let trimmed = project.inputs[0].headTrimmedInStep(toProjectTime: 4)
        #expect(trimmed == SyncSettings(startPositionInInput: 4, offsetInProject: 4))
        #expect(trimmed == VideoTrimming.headTrimmed(project.inputs[0].sync, toProjectTime: 4))
        project.seat(around: project.inputs[0].id, at: trimmed, lineUps: Self.lineUps)
        #expect(Array(project.inputs.dropFirst()) == Array(before.inputs.dropFirst()))
        Self.expectInStep(project)
    }

    /// Pulled out past the first frame, the bar stops at it: `headTrimmed` moves the clip on without it.
    @Test func aHeadPulledPastTheFirstFrameStopsThere() {
        let sync = SyncSettings(startPositionInInput: 2, offsetInProject: 10, playSpeed: 2)
        let clip = Self.clip(Self.front, "front", sync)
        #expect(
            clip.headTrimmedInStep(toProjectTime: 3)
                == SyncSettings(startPositionInInput: 0, offsetInProject: 9, playSpeed: 2))
        #expect(clip.headTrimmedInStep(toProjectTime: 9.5).startPositionInInput == 1)
        // One whose head is before the project begins is cut at the beginning.
        let early = Self.clip(Self.front, "front", SyncSettings(offsetInProject: -3))
        #expect(
            early.headTrimmedInStep(toProjectTime: -1) == SyncSettings(startPositionInInput: 3, offsetInProject: 0))
        // And one with a trim of its own at the first frame the trim leaves.
        let trimmed = Self.clip(
            Self.front, "front", SyncSettings(offsetInProject: 10), trim: TrimRange(start: 4, end: nil))
        #expect(
            trimmed.headTrimmedInStep(toProjectTime: 2) == SyncSettings(startPositionInInput: 4, offsetInProject: 10))
        #expect(
            trimmed.headTrimmedInStep(toProjectTime: 12) == SyncSettings(startPositionInInput: 6, offsetInProject: 12))
    }

    @Test func aClipWhoseTrimHidesItsHeadIsSeatedByWhatPlays() {
        var project = Project(
            inputs: [Self.clip(Self.front, "front", trim: TrimRange(start: 5, end: nil)), Self.data()])
        project.follow(Self.session, lineUps: Self.lineUps)
        #expect(project.inputs[1].sync.startPositionInInput == 105, "its picture begins 5 s in")
    }

    @Test func bothHalvesOfASplitStayInStep() throws {
        var project = Self.seated()
        let split = try #require(
            VideoTrimming.split(project.inputs[0].sync, trim: .none, atProjectTime: 30, fullDuration: 200))
        project.inputs.insert(
            Self.clip(Self.front, "second half", split.secondSync, trim: split.secondTrim), at: 1)
        let before = project
        #expect(project.follow(Self.session, lineUps: Self.lineUps).isEmpty && project == before)
        project.seat(
            around: project.inputs[1].id, at: SyncSettings(startPositionInInput: 30, offsetInProject: 35),
            lineUps: Self.lineUps)
        #expect(project.inputs[0].sync.offsetInProject == 5)
        Self.expectInStep(project)
    }

    @Test func aSpeedIsTheWholeSessions() {
        var project = Self.seated()
        project.seat(around: project.inputs[0].id, at: SyncSettings(playSpeed: 2), lineUps: Self.lineUps)
        #expect(project.inputs.map(\.sync.playSpeed) == [2, 2, 2])
        #expect(project.inputs[1].sync.offsetInProject == 3.75)
        Self.expectInStep(project)
        // A clip at another speed is in step with the data nowhere, and has no line-up to read back.
        project.inputs[1].sync.playSpeed = 1
        #expect(project.lineUps(ofSession: Self.session) == [Self.front: 100])
    }

    // MARK: - What rides along

    @Test func aSecondLoggerKeepsItsPlaceBesideTheFirst() {
        var project = Self.seated([
            Self.data("ecu", entry: nil, joined: Self.session, SyncSettings(startPositionInInput: 42)),
            Self.data("new", entry: nil, joined: Self.session),
        ])
        /// The second logger's own second less the first's, at a project time.
        func apart(at time: Double) -> Double {
            project.inputs[3].sync.inputTime(forProjectTime: time)
                - project.inputs[2].sync.inputTime(forProjectTime: time)
        }
        #expect(abs(apart(at: 0) - 42) < 1e-9)
        project.follow(Self.session, lineUps: [Self.front: 101.0, Self.rear: 108.5])
        #expect(abs(project.inputs[2].sync.inputTime(forProjectTime: 0) - 101) < 1e-9)
        #expect(abs(apart(at: 0) - 42) < 1e-9)
        project.seat(around: project.inputs[0].id, at: SyncSettings(offsetInProject: 10), lineUps: [Self.front: 101])
        #expect(abs(project.inputs[2].sync.inputTime(forProjectTime: 10) - 101) < 1e-9)
        #expect(abs(apart(at: 10) - 42) < 1e-9)
        #expect(project.inputs[4].sync == .identity, "one not lined up yet is not moved")
    }

    @Test func aCamerasOwnTelemetryStaysWithItsClip() {
        var gps = Self.data("rear GPS", entry: nil, SyncSettings(offsetInProject: 7.5))
        gps.source = MediaReference(path: "rear.mp4")
        var atStart = Self.data("front GPS", entry: UUID())
        atStart.source = MediaReference(path: "front.mp4")
        let stranger = Self.data("other day", entry: UUID())
        var project = Self.seated([gps, atStart, stranger])
        project.seat(around: project.inputs[0].id, at: SyncSettings(offsetInProject: 10), lineUps: Self.lineUps)
        #expect(project.inputs[3].sync == project.inputs[1].sync)
        #expect(project.inputs[4].sync == project.inputs[0].sync)
        #expect(project.inputs[5].sync == .identity, "data of another session is not this one's to move")
    }

    @Test func anotherSessionAndItsClipsAreNotMoved() {
        var other = Self.clip(UUID(), "other", SyncSettings(offsetInProject: 60))
        other.logbookClip?.sessionID = UUID()
        var project = Self.seated([other])
        project.seat(around: project.inputs[0].id, at: SyncSettings(offsetInProject: 10), lineUps: Self.lineUps)
        #expect(project.inputs[3] == other)
    }

    // MARK: - Before the video begins

    /// A clip that ended before 0 could not be put in the composition, and nothing would play.
    @Test func theSessionGoesLaterRatherThanLoseAClip() {
        var project = Self.seated()
        let lengths = [project.inputs[0].id: 30.0, project.inputs[1].id: 30.0]
        let far = [Self.front: 100.0, Self.rear: 60.0]
        project.follow(Self.session, lineUps: far, lengths: lengths)
        #expect(project.inputs[1].sync.offsetInProject == 0 && project.inputs[0].sync.offsetInProject == 40)
        Self.expectInStep(project, lineUps: far)
        // One that only begins before 0 plays from there, as a clip moved there by hand does.
        project = Self.seated()
        project.follow(Self.session, lineUps: [Self.front: 100.0, Self.rear: 90], lengths: lengths)
        #expect(project.inputs.prefix(2).map(\.sync.offsetInProject) == [0, -10])
    }

    @Test func aClipIsHeldWhereItsSessionBegins() {
        let project = Self.seated()
        #expect(project.leastOffset(ofClip: project.inputs[0].id, lineUps: Self.lineUps) == 0)
        #expect(project.leastOffset(ofClip: project.inputs[1].id, lineUps: Self.lineUps) == 7.5)
        #expect(project.leastOffset(ofClip: project.inputs[1].id, lineUps: [:]) == 0, "it moves alone")
    }
}
