import Foundation
import Testing

@testable import ProjectModel

/// A project remembers that a video was exported from it (#793): reopened, it asked for the export
/// again, and Getting Started un-ticked the step.
@Suite("The export a project remembers (#793)")
struct ProjectExportRecordTests {
    @Test func theRecordIsSavedAndAbsentInOlderProjects() throws {
        var project = Project()
        #expect(!project.exported)
        project.exported = true
        #expect(try Project.decode(try project.encoded()).exported)
        // Written by every build that has it, so an absent key is a project saved before.
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        #expect(json["exported"] as? Bool == true)
        json["exported"] = nil
        #expect(!(try Project.decode(try JSONSerialization.data(withJSONObject: json)).exported))
    }

    /// An undo restores an earlier snapshot of the project; the export, which cannot be taken
    /// back, stays recorded, and nothing else of the snapshot changes.
    @Test func anEarlierSnapshotKeepsTheRecordOfTheExport() {
        var before = Project()
        before.markers = [Marker(time: 1, name: "Turn 1")]
        var now = before
        now.markers = []
        now.exported = true
        let restored = before.keepingRecords(of: now)
        #expect(restored.exported)
        #expect(restored.markers == before.markers)
        #expect(before.keepingRecords(of: before) == before)
    }
}
