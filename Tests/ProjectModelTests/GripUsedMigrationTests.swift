import Foundation
import Testing

@testable import ProjectModel

/// #828 reads the Grip Used attribute from the GPS on laps whose recorded G does not follow the car,
/// and an object bound to it draws that into the video. A project saved before keeps what it drew.
@Suite("Grip Used migration (#828)")
struct GripUsedMigrationTests {
    var project: Project {
        Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.csv"), kind: .data(DataInputSettings()))
        ])
    }

    @Test(arguments: [11, 13])
    func aProjectSavedBeforeKeepsItsGripUsed(schema: Int) throws {
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = schema
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.schemaVersion == Project.currentSchemaVersion)
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.legacyGripUsedUnchecked)
        #expect(settings.legacyMappedGUnchecked == (schema < 12), "schema 12 already checked Coaching's G")
        let again = try #require(try Project.decode(try opened.encoded()).dataInputs.first?.dataSettings)
        #expect(again.legacyGripUsedUnchecked)
    }

    @Test func aProjectMadeSinceReadsTheNewWay() throws {
        let settings = try #require(try Project.decode(try project.encoded()).dataInputs.first?.dataSettings)
        #expect(!settings.legacyGripUsedUnchecked)
    }
}
