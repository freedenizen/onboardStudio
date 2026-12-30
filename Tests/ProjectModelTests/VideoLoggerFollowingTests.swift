import Foundation
import Testing

@testable import ProjectModel

/// The file of a session's other logger in a video, lined up as the session has it or as the video says (#936).
@Suite("A video follows its session's other loggers (#936)")
struct VideoLoggerFollowingTests {
    typealias Seating = SeatingTests
    static let byRPM = LoggerLineUp(offset: 17.5, origin: .match(role: "rpm", score: 0.99))
    static let byHand = LoggerLineUp(offset: 18, origin: .byHand)

    static func own(_ sync: SyncSettings) -> Input { Seating.data("log", sync) }

    static func logger(_ sync: SyncSettings = .identity, follows lineUp: LoggerLineUp?? = .some(byRPM)) -> Input {
        var input = Seating.data("ecu", entry: nil, joined: Seating.session, sync)
        input.changeDataSettings {
            guard let lineUp else { return }
            ($0.followsLogbookLineUp, $0.logbookLineUp) = (true, lineUp)
        }
        return input
    }

    /// The session's own second that `logger` shows as `lineUp` has it, less the one the own file shows.
    static func apart(_ project: Project, _ lineUp: LoggerLineUp, at time: Double) throws -> Double {
        let own = try #require(project.dataInputs.first { $0.dataSettings?.logbookEntryID != nil })
        let logger = try #require(project.dataInputs.first { $0.dataSettings?.isOtherLogger == true })
        return logger.sync.inputTime(forProjectTime: time) + lineUp.offset - own.sync.inputTime(forProjectTime: time)
    }

    static func expectInStep(
        _ project: Project, _ lineUp: LoggerLineUp = byRPM, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        for time in [0.0, 7.25, 60] {
            #expect(abs(try apart(project, lineUp, at: time)) < 1e-6, sourceLocation: sourceLocation)
        }
    }

    // MARK: - Where it sits

    @Test func itLiesBesideTheOwnFileWhereverThatIs() throws {
        let own = Self.own(SyncSettings(startPositionInInput: 30, offsetInProject: 4, playSpeed: 2))
        var project = Project(inputs: [own, Self.logger()])
        project.seatLoggers()
        try Self.expectInStep(project)
        #expect(project.inputs[1].sync.playSpeed == 2 && project.inputs[0] == own)
        project.inputs[0].sync.startPositionInInput = 12
        project.seatLoggers()
        try Self.expectInStep(project)
        // There already, however it is written, it is not touched.
        let halved = SyncSettings(
            startPositionInInput: project.inputs[1].sync.inputTime(forProjectTime: 10), offsetInProject: 10,
            playSpeed: 2)
        project.inputs[1].sync = halved
        project.seatLoggers()
        #expect(project.inputs[1].sync == halved)
    }

    @Test func itGoesWithTheClipsOfItsSession() throws {
        var project = Seating.seated([Self.logger()])
        try Self.expectInStep(project)
        let clip = project.inputs[0].id
        project.updateInStep(clip) { $0.sync.offsetInProject += 5 }
        Seating.expectInStep(project)
        try Self.expectInStep(project)
        project.follow(Seating.session, lineUps: [Seating.front: 90, Seating.rear: 97.5])
        try Self.expectInStep(project)
    }

    @Test func onlyAFollowerBesideTheOwnFileHasNoPlaceOfItsOwn() throws {
        let own = Self.own(SyncSettings(startPositionInInput: 30))
        let place = SyncSettings(startPositionInInput: 3)
        let cases: [([Input], Bool)] = [
            ([own, Self.logger(place)], true),
            // Not lined up there, with a line-up of the video's, and without the file it lies beside.
            ([own, Self.logger(place, follows: .some(nil))], false),
            ([own, Self.logger(place, follows: nil)], false),
            ([Self.logger(place)], false),
        ]
        for (inputs, takes) in cases {
            var project = Project(inputs: inputs)
            let id = try #require(project.inputs.last?.id)
            #expect(project.takesLineUpFromLogbook(id) == takes && project.takesSyncFromLogbook(id) == takes)
            project.seatLoggers()
            #expect((project.inputs.last?.sync != place) == takes)
        }
    }

    /// Being lined up with the session says nothing of the video, and its camera is the session's.
    @Test func aLoggerInItsPlaceIsNotDataLinedUpWithTheClip() throws {
        let clips = ["a", "b"].map {
            Input(label: $0, source: MediaReference(path: "\($0).mp4"), kind: .video(VideoInputSettings()))
        }
        var project = Project(inputs: clips + [Seating.data(), Self.logger()])
        project.seatLoggers()
        #expect(project.inputs[3].sync != .identity && !project.isDataLinedUpWithVideo)
        #expect(project.camera(for: project.inputs[3].id) == clips[0].id)
        project.useOwnLineUp(project.inputs[3].id)
        #expect(project.isDataLinedUpWithVideo && project.camera(for: project.inputs[3].id) == clips[1].id)
    }

    // MARK: - Following

    @Test func aChangeInTheLogbookMovesItAndOneThatIsTheSameDoesNot() throws {
        var project = Project(inputs: [Self.own(SyncSettings(startPositionInInput: 30)), Self.logger()])
        project.seatLoggers()
        let id = project.inputs[1].id
        let same = project
        #expect(project.followLoggers { _ in Self.byRPM }.isEmpty && project == same)
        // Taken off the session, or its line-up cleared: it stays beside the file.
        #expect(project.followLoggers { _ in nil }.isEmpty && project == same)

        #expect(project.followLoggers { _ in Self.byHand } == [LoggerMove(input: id, seconds: 0.5)])
        try Self.expectInStep(project, Self.byHand)
        // By hand to where it was: said, and nothing moves.
        let there = LoggerLineUp(offset: 18, origin: .match(role: "speed", score: 0.98))
        #expect(project.followLoggers { _ in there }.isEmpty)
        #expect(project.inputs[1].dataSettings?.logbookLineUp == there)

        var waiting = Project(
            inputs: [Self.own(SyncSettings(startPositionInInput: 30)), Self.logger(follows: .some(nil))])
        #expect(waiting.followLoggers { _ in Self.byRPM } == [LoggerMove(input: waiting.inputs[1].id, seconds: nil)])
        try Self.expectInStep(waiting)
    }

    @Test func aVideosOwnLineUpIsNotTouchedAndTheWayBackIsTheLogbooks() throws {
        var project = Project(inputs: [Self.own(SyncSettings(startPositionInInput: 30)), Self.logger()])
        project.seatLoggers()
        let id = project.inputs[1].id
        let seated = project.inputs[1].sync
        project.useOwnLineUp(id)
        #expect(project.inputs[1].sync == seated && !project.takesLineUpFromLogbook(id))
        #expect(project.followLoggers { _ in Self.byHand }.isEmpty && project.inputs[1].sync == seated)
        project.inputs[0].sync.startPositionInInput = 0
        project.seatLoggers()
        #expect(project.inputs[1].sync == seated)
        project.useLogbookLineUp(id, copy: Self.byHand)
        try Self.expectInStep(project, Self.byHand)
    }

    /// One that has nothing to follow yet is the driver's once they put it somewhere.
    @Test func placedByHandWhileThereIsNoLineUpItStays() {
        var logger = Self.logger(follows: .some(nil))
        let before = logger
        logger.keepPlaceByHand(since: before)
        #expect(logger == before)
        logger.sync.startPositionInInput = 4
        logger.keepPlaceByHand(since: before)
        #expect(logger.dataSettings?.followsLogbookLineUp == false && logger.sync.startPositionInInput == 4)
    }

    @Test func relinkedToAnotherFileItStaysWhereItIs() {
        var logger = Self.logger(SyncSettings(startPositionInInput: 4))
        let before = logger
        #expect(!logger.relinkLineUp(.asBefore) && !logger.relinkLineUp(.session) && logger == before)
        let stopped = logger.relinkLineUp(.other)
        #expect(stopped)
        #expect(logger.sync == before.sync && logger.dataSettings?.followsLogbookLineUp == false)
    }

    // MARK: - Its mapping and its processing

    @Test func itsSessionsMappingAndProcessingReachIt() {
        var logger = Self.logger()
        logger.changeDataSettings {
            $0.logbookMapping = .init()
            $0.followProcessing(DataProcessing())
        }
        var project = Project(inputs: [logger])
        let table = AttributeMappingTable(["oilPressure": AttributeMapping(source: "Sump")])
        #expect(project.followMappings { $0 == Seating.session ? table : nil }.map(\.roles) == [["oilPressure"]])
        #expect(
            project.followProcessing { $0 == Seating.session ? DataProcessing(smoothingSeconds: 1) : nil }.count == 1)
        let settings = project.inputs[0].dataSettings
        #expect(settings?.logbookMapping == table && settings?.smoothingSeconds == 1)
        #expect(settings?.readsAsOtherLogger == true)
        #expect(project.mappingLevels { $0 == Seating.session }.followers == [logger.id: Seating.session])
        // An old video's is not asked about (#935).
        project.inputs[0].changeDataSettings {
            $0.followsLogbookProcessing = false
            $0.isProcessingUnanswered = true
        }
        let entry = LogbookEntry(file: .init(path: "/a", contentHash: "a", byteCount: 1, importerID: ""))
        let mappings = LogbookMappings(allSessions: .init(), processing: .init(), cars: [])
        #expect(
            project.processingQuestion(files: [logger.id: entry.id], in: mappings) { _ in entry } == nil)
    }

    // MARK: - The file

    @Test func itIsSavedAndReadBack() throws {
        var project = Project(inputs: [Seating.data(), Self.logger()])
        project.seatLoggers()
        #expect(try Project.decode(project.encoded()) == project)
        // One this build cannot read is none; where the file sits is its sync.
        let text = try #require(String(bytes: project.encoded(), encoding: .utf8)).replacing(
            "\"match\"", with: "\"later\"")
        let read = try Project.decode(Data(text.utf8))
        #expect(read.inputs[1].dataSettings?.logbookLineUp == nil && read.inputs[1].sync == project.inputs[1].sync)
    }

    @Test func aProjectOfAnEarlierVersionDoesNotFollow() throws {
        var old = Project(inputs: [Seating.data(), Self.logger(SyncSettings(startPositionInInput: 4))])
        old.schemaVersion = 23
        var read = try Project.decode(old.encoded())
        #expect(read.schemaVersion == Project.currentSchemaVersion)
        #expect(read.inputs[1].dataSettings?.followsLogbookLineUp == false)
        #expect(read.followLoggers { _ in Self.byHand }.isEmpty)
        #expect(read.inputs.map(\.sync) == old.inputs.map(\.sync))
    }

    // MARK: - The words

    @Test func theInspectorSaysWhoseLineUpItIs() {
        func words(_ settings: DataInputSettings?, _ isInLogbook: Bool, _ lineUp: LoggerLineUp?) -> (
            ProcessingSource, String
        ) {
            let standing = LoggerLineUpStanding(settings ?? .init(), isInLogbook: isInLogbook, lineUp: lineUp)
            return (standing.source, LoggerFollowingWording.words(standing, first: "gps"))
        }
        let (follower, waiting) = (Self.logger().dataSettings, Self.logger(follows: .some(nil)).dataSettings)
        let own = Self.logger(follows: nil).dataSettings
        #expect(
            words(follower, true, Self.byRPM) == (
                .logbook, "Lined up with “gps” by RPM (match 0.99) in the Logbook, and moves with it."
            ))
        #expect(
            words(follower, true, Self.byHand) == (
                .logbook, "Lined up with “gps” by hand in the Logbook, and moves with it."
            ))
        #expect(words(follower, true, nil).1.hasPrefix("Its session no longer has it lined up. It stays"))
        #expect(
            words(waiting, true, nil) == (
                .logbook,
                "Its session does not have it lined up yet. Until it does, the file is where this video puts it."
            ))
        #expect(
            words(follower, false, nil).0 == .kept && words(follower, false, nil).1.hasSuffix("by RPM (match 0.99)."))
        #expect(words(waiting, false, nil).0 == .kept)
        #expect(words(own, true, Self.byRPM).0 == .own)

        let id = InputID()
        func followed(_ seconds: Double?) -> String? {
            LoggerFollowingWording.followed([.init(input: id, seconds: seconds)]) { _ in "ecu" }
        }
        #expect(followed(0.5) == "“ecu” moved 0.50 s later with its session’s line-up in the Logbook.")
        #expect(followed(-2)?.contains("2.00 s earlier") == true)
        #expect(followed(nil) == "“ecu” is lined up as its session is in the Logbook.")
        #expect(LoggerFollowingWording.followed([]) { _ in "ecu" } == nil)
        #expect(LoggerFollowingWording.missing([]) == nil)
        #expect(LoggerFollowingWording.missing(["a.csv", "b.csv"])?.contains("“a.csv” and “b.csv”, were not") == true)
    }
}
