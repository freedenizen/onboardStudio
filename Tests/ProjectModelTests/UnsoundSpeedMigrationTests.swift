import Foundation
import Testing

@testable import ProjectModel

/// #780 leaves the speed recorded where the GPS was unsound out of what a project shows. A project
/// saved before shows every reading, as it did.
@Suite("Unsound speed migration (#780)")
struct UnsoundSpeedMigrationTests {
    var project: Project {
        Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.csv"), kind: .data(DataInputSettings()))
        ])
    }

    @Test func aProjectSavedAtSchema9ShowsEverySpeedReading() throws {
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = 9
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.schemaVersion == 10 && Project.currentSchemaVersion == 10)
        #expect(opened.dataInputs.first?.dataSettings?.legacyUnsoundSpeedShown == true)
        #expect(opened.dataInputs.first?.dataSettings?.legacyNoGripNotes == false, "schema 9 already had it")
        // Saved again, it keeps showing them.
        let again = try Project.decode(try opened.encoded())
        #expect(again.dataInputs.first?.dataSettings?.legacyUnsoundSpeedShown == true)
    }

    @Test func anOlderProjectGetsEveryStepUpToIt() throws {
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = 6
        let settings = try #require(
            try Project.decode(try JSONSerialization.data(withJSONObject: root)).dataInputs
                .first?.dataSettings)
        #expect(settings.legacyExactDistances && settings.legacyNoGripNotes && settings.legacyUnsoundSpeedShown)
    }

    @Test func aProjectMadeSinceLeavesThemOut() throws {
        #expect(project.schemaVersion == Project.currentSchemaVersion)
        let opened = try Project.decode(try project.encoded())
        #expect(opened.dataInputs.first?.dataSettings?.legacyUnsoundSpeedShown == false)
        #expect(DataInputSettings().legacyUnsoundSpeedShown == false)
    }

    @Test func theBridgeIsThreeSecondsAndIsSaved() throws {
        #expect(DataInputSettings.defaultUnsoundBridgeSeconds == 3)
        #expect(DataInputSettings().unsoundBridgeSeconds == 3)
        var settings = DataInputSettings()
        settings.unsoundBridgeSeconds = 1.5
        let data = try JSONEncoder().encode(settings)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["unsoundBridgeSeconds"] as? Double == 1.5)
        #expect(root["legacyUnsoundSpeedShown"] as? Bool == false)
        #expect(try JSONDecoder().decode(DataInputSettings.self, from: data) == settings)
    }

    @Test func settingsWrittenBeforeReadTheDefaultBridge() throws {
        let decoded = try JSONDecoder().decode(DataInputSettings.self, from: Data("{}".utf8))
        #expect(decoded.unsoundBridgeSeconds == 3)
        #expect(decoded.legacyUnsoundSpeedShown == false, "the migration decides, not the decoder")
    }
}
