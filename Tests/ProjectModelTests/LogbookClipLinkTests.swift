import Foundation
import Testing

@testable import ProjectModel

/// The link from a video input to its Logbook clip, and projects saved before it (#930).
@Suite("A clip's link to the Logbook (#930)")
struct LogbookClipLinkTests {
    static let session = UUID()
    static let link = LogbookClipLink(clipID: UUID(), sessionID: session)
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/schema-18.onboardproj/project.json")

    static func clip(_ link: LogbookClipLink? = nil) -> Input {
        var input = Input(
            label: "clip", source: MediaReference(path: "clip.mp4"), kind: .video(VideoInputSettings()))
        input.logbookClip = link
        return input
    }

    static func data(of session: UUID? = session) -> Input {
        var settings = DataInputSettings()
        settings.logbookEntryID = session
        return Input(label: "data", source: MediaReference(path: "log.csv"), kind: .data(settings))
    }

    static func root(_ project: Project) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
    }

    // MARK: - The file

    @Test func theLinkIsKept() throws {
        let opened = try Project.decode(try Project(inputs: [Self.clip(Self.link), Self.data()]).encoded())
        #expect(opened.inputs[0].logbookClip == Self.link)
        #expect(opened.followedSessions == [Self.session])
    }

    @Test func aClipWithoutOneWritesNothing() throws {
        let text = try #require(String(data: try Project(inputs: [Self.clip()]).encoded(), encoding: .utf8))
        #expect(!text.contains("logbookClip"))
    }

    @Test func aDamagedLinkIsNone() throws {
        let text = try #require(String(data: try Project(inputs: [Self.clip(Self.link)]).encoded(), encoding: .utf8))
        let damaged = text.replacing(Self.link.clipID.uuidString, with: "not an id")
        #expect(try Project.decode(Data(damaged.utf8)).inputs[0].logbookClip == nil)
    }

    @Test func onlyAVideoInputTakesOne() {
        var data = Self.data()
        data.logbookClip = Self.link
        #expect(data == Self.data(of: Self.session).with(id: data.id))
    }

    // MARK: - Saved before

    /// Written by the build before (`Tests/Fixtures/README.md`): every sync as it was, to the last digit.
    @Test func aProjectSavedAtSchema18KeepsItsSyncs() throws {
        let saved = try Data(contentsOf: Self.fixture)
        let raw = try JSONDecoder().decode(Project.self, from: saved)
        #expect(raw.schemaVersion == 18)
        let opened = try Project.decode(saved)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 19)
        #expect(
            opened.inputs.map(\.sync) == [
                SyncSettings(startPositionInInput: 0.5, offsetInProject: 0.25),
                SyncSettings(startPositionInInput: 0.1, offsetInProject: 1),
                SyncSettings(startPositionInInput: 1_767_150_797.75, offsetInProject: 0.25),
            ])
        #expect(opened.followedSessions.isEmpty)
        // Nothing but the version is changed by opening it, and a data file is pinned to the reading its
        // build had of a RaceChrono session that was resumed (#1002, #1004), to its own traffic marks (#937), and to be asked about its processing (#935).
        var expected = raw
        expected.schemaVersion = Project.currentSchemaVersion
        for index in expected.inputs.indices {
            expected.inputs[index].changeDataSettings {
                ($0.legacyFirstRecordingOnly, $0.isProcessingUnanswered) = (true, true)
                ($0.legacyLapsAcrossStops, $0.legacyOwnTraffic) = (true, true)
            }
        }
        #expect(opened == expected)
    }

    /// Whatever the file says: no build before could follow the Logbook, so none that says 18 does.
    @Test func aProjectThatSays18FollowsNothing() throws {
        var root = try Self.root(Project(inputs: [Self.clip(Self.link), Self.data()]))
        root["schemaVersion"] = 18
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.inputs[0].logbookClip == nil)
        #expect(opened.inputs[1].dataSettings?.logbookEntryID == Self.session, "nothing else is changed")
    }

    // MARK: - Which clips may follow

    @Test func aClipWithItsOwnSyncKeepsTheSessionsData() {
        let clip = Self.clip()
        let holding = { (project: Project) in project.clipsHolding(Self.session).map(\.id) }
        #expect(holding(Project(inputs: [clip, Self.data()])) == [clip.id])
        #expect(holding(Project(inputs: [Self.data()])).isEmpty, "no picture is in step with it yet")
        #expect(holding(Project(inputs: [clip])).isEmpty, "nothing of the session is there")
        #expect(holding(Project(inputs: [Self.clip(Self.link), clip, Self.data()])).isEmpty)
        #expect(holding(Project(inputs: [clip, Self.data(of: UUID())])).isEmpty)
        let project = Project(inputs: [clip, Self.data()])
        #expect(project.clipsHolding(Self.session, against: [clip.id]).isEmpty, "it holds nothing against itself")
    }

    /// A title added before the session's file does not keep its clip from following (#930): nothing has
    /// lined the file up with it. Once something has, it does, whoever did it.
    @Test func aTitleThatWasThereFirstHoldsNothingUntilTheDataIsLinedUpWithIt() {
        let title = Self.clip()
        var data = Self.data()
        let new = Project(inputs: [title, data])
        #expect(new.clipsHolding(Self.session, neverPlaced: [data.id]).isEmpty)
        #expect(new.clipsHolding(Self.session).map(\.id) == [title.id], "in a saved file, 0 may be its place")
        data.sync.startPositionInInput = 12
        let placed = Project(inputs: [title, data])
        #expect(placed.clipsHolding(Self.session, neverPlaced: [data.id]).map(\.id) == [title.id])
    }

    @Test func whatGoesWithTheSessionFollowsToo() {
        var second = Self.data(of: UUID())
        if case .data(var settings) = second.kind {
            settings.logbookEntryID = nil
            settings.joinedLogbookEntryID = Self.session
            second.kind = .data(settings)
        }
        let other = Self.data(of: UUID()).with(id: InputID())
        let project = Project(inputs: [Self.clip(Self.link), Self.data(), second, other])
        #expect(project.inputs.map { project.followsLogbook($0.id) } == [false, true, true, false])
        // Only the session's own file has no sync of its own to look at.
        #expect(project.inputs.map { project.takesSyncFromLogbook($0.id) } == [false, true, false, false])
        var stopped = project
        stopped.stopFollowing(Self.session)
        #expect(!stopped.inputs.contains { stopped.followsLogbook($0.id) })
    }

    /// Coaching and Compare Laps look for the camera that filmed the data.
    @Test func theCameraOfASessionIsAClipOfIt() {
        var data = Self.data()
        data.sync = SyncSettings(startPositionInInput: 40)
        let title = Self.clip().with(id: InputID())
        let camera = Self.clip(Self.link).with(id: InputID())
        #expect(Project(inputs: [title, camera, data]).camera(for: data.id) == camera.id)
        #expect(Project(inputs: [title, data]).camera(for: data.id) == title.id, "as it was, without a link")
    }

    @Test func stoppingLeavesEverySyncAsItIs() {
        let other = LogbookClipLink(clipID: UUID(), sessionID: UUID())
        var project = Project(inputs: [Self.clip(Self.link), Self.data(), Self.clip(other)])
        project.inputs[1].sync = SyncSettings(startPositionInInput: 12, offsetInProject: 3)
        let before = project
        project.stopFollowing(Self.session)
        #expect(project.inputs.map(\.sync) == before.inputs.map(\.sync))
        #expect(project.followedSessions == [other.sessionID])
        #expect(project.data(following: Self.session).isEmpty)
    }
}

extension Input {
    fileprivate func with(id: InputID) -> Input {
        var copy = self
        copy.id = id
        return copy
    }
}
