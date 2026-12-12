import Foundation
import Testing

@testable import ProjectModel

/// #830 reads Coaching's grip with every lap counting a turn right positive, and a Corner Callout
/// draws what Coaching says. A project saved before keeps each lap's lateral G as recorded.
@Suite("Coaching's grip turns migration (#830)")
struct GripTurnsMigrationTests {
    var project: Project {
        Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.csv"), kind: .data(DataInputSettings()))
        ])
    }

    @Test(arguments: [11, 14])
    func aProjectSavedBeforeKeepsItsGripReading(schema: Int) throws {
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = schema
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion == 15)
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.legacyGripTurnsAsRecorded)
        #expect(settings.legacyGripUsedUnchecked == (schema < 14), "schema 14 already checked Grip Used")
        let again = try #require(try Project.decode(try opened.encoded()).dataInputs.first?.dataSettings)
        #expect(again.legacyGripTurnsAsRecorded)
    }

    @Test func aProjectMadeSinceReadsTheNewWay() throws {
        let settings = try #require(try Project.decode(try project.encoded()).dataInputs.first?.dataSettings)
        #expect(!settings.legacyGripTurnsAsRecorded)
    }
}
