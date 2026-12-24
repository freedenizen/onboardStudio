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
        // Nothing but the version is changed by opening it.
        var expected = raw
        expected.schemaVersion = Project.currentSchemaVersion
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

    @Test func aClipAddedToASessionThatKeepsItsOwnSyncDoesNotFollow() {
        #expect(!Project(inputs: [Self.clip(), Self.data()]).mayFollow(Self.session))
        #expect(Project(inputs: [Self.data()]).mayFollow(Self.session), "no picture is in step with it yet")
        #expect(Project(inputs: [Self.clip()]).mayFollow(Self.session), "nothing of the session is there")
        #expect(Project(inputs: [Self.clip(Self.link), Self.clip(), Self.data()]).mayFollow(Self.session))
        #expect(Project(inputs: [Self.clip(), Self.data(of: UUID())]).mayFollow(Self.session))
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
