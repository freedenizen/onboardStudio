import Foundation
import Testing

@testable import ProjectModel

/// #1002 reads every recording of a RaceChrono session that was stopped and resumed. A project
/// saved before drew the first recording alone, and goes on reading its archive that way.
@Suite("Resumed session migration (#1002)")
struct ResumedSessionMigrationTests {
    func saved(schema: Int) throws -> Data {
        let project = Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.rcz"), kind: .data(DataInputSettings()))
        ])
        var root = try #require(JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = schema
        let text = try #require(String(bytes: JSONSerialization.data(withJSONObject: root), encoding: .utf8))
        // As a build that had never heard of the key wrote it, wherever among the keys it came.
        let without = text.replacing("\"legacyFirstRecordingOnly\":false,", with: "")
            .replacing(",\"legacyFirstRecordingOnly\":false", with: "")
        return Data(without.utf8)
    }

    @Test func aProjectSavedAtSchema20ReadsTheFirstRecordingAlone() throws {
        let old = try saved(schema: 20)
        #expect(String(bytes: old, encoding: .utf8)?.contains("legacyFirstRecordingOnly") == false)
        let opened = try Project.decode(old)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 21)
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.legacyFirstRecordingOnly)
        #expect(!settings.legacyNumberedChannels, "only the step it missed")
        // Saved again and opened, it stays as it was.
        let again = try Project.decode(try opened.encoded())
        #expect(again.dataInputs.first?.dataSettings?.legacyFirstRecordingOnly == true)
    }

    @Test func aNewProjectReadsEveryRecording() throws {
        #expect(!DataInputSettings().legacyFirstRecordingOnly)
        let opened = try Project.decode(try saved(schema: Project.currentSchemaVersion))
        #expect(opened.dataInputs.first?.dataSettings?.legacyFirstRecordingOnly == false)
    }

    @Test func theSettingIsAlwaysWritten() throws {
        let project = Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.rcz"), kind: .data(DataInputSettings()))
        ])
        let text = try #require(String(bytes: try project.encoded(), encoding: .utf8))
        #expect(text.contains("\"legacyFirstRecordingOnly\""))
        #expect(text.contains("\"legacyLapsAcrossStops\"") && text.contains("\"legacyOwnTraffic\""))
    }

    /// #1004: the lap at each stop of a resumed session's CSV ran on into the next recording.
    @Test func aProjectSavedAtSchema24KeepsALapAcrossEachStop() throws {
        let opened = try Project.decode(try saved(schema: 24))
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.legacyLapsAcrossStops && !settings.legacyFirstRecordingOnly, "only the step it missed")
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 25)
        let again = try Project.decode(try opened.encoded())
        #expect(again.dataInputs.first?.dataSettings?.legacyLapsAcrossStops == true)
        #expect(!DataInputSettings().legacyLapsAcrossStops)
        let new = try Project.decode(try saved(schema: Project.currentSchemaVersion))
        #expect(new.dataInputs.first?.dataSettings?.legacyLapsAcrossStops == false)
    }
}
