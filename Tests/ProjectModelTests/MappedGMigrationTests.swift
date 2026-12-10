import Foundation
import Testing

@testable import ProjectModel

/// #818 changes two things Coaching says, both drawn into the video by the debrief's title card and
/// Corner Callouts: the gap between two laps, and grip and braking read from mapped G that does not
/// follow the car. A project saved before keeps what it drew.
@Suite("Coaching gap and mapped G migration (#818)")
struct MappedGMigrationTests {
    var project: Project {
        Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.csv"), kind: .data(DataInputSettings()))
        ])
    }

    @Test func aProjectSavedAtSchema11KeepsItsCoaching() throws {
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = 11
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.schemaVersion == Project.currentSchemaVersion)
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.legacyGapAtReferenceEnd && settings.legacyMappedGUnchecked)
        #expect(!settings.legacyNoGripNotes && !settings.legacyUnsoundSpeedShown, "schema 11 already had them")
        let again = try #require(try Project.decode(try opened.encoded()).dataInputs.first?.dataSettings)
        #expect(again.legacyGapAtReferenceEnd && again.legacyMappedGUnchecked)
    }

    @Test func aProjectMadeSinceReadsTheNewWay() throws {
        let settings = try #require(try Project.decode(try project.encoded()).dataInputs.first?.dataSettings)
        #expect(!settings.legacyGapAtReferenceEnd && !settings.legacyMappedGUnchecked)
    }
}
