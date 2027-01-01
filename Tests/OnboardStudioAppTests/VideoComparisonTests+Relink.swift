import AppKit
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

// A data file relinked to another drive leaves its session, and the session keeps what it has (#993).
extension VideoComparisonTests {
    /// Of a video of the session, its data file pointed at the fixture `name`, once that has been read.
    private func video(of entry: LogbookEntry, relinkedTo name: String) async throws -> EditorModel {
        let editor = try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
        let input = try #require(editor.project.dataInputs.first)
        #expect(input.dataSettings?.logbookEntryID == entry.id)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/\(name)")
        // The choice is entered after the files were compared, in no group of the test's.
        editor.undoManager?.groupsByEvent = true
        editor.relink(input, to: fixture)
        try await wait("not relinked") {
            editor.project.dataInputs.first?.source != input.source && editor.compileReads == nil
                && editor.sessions[input.id] != nil
        }
        return editor
    }

    @Test func aFileRelinkedToAnotherDriveLeavesItsSessionAsItWas() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let editor = try await video(of: made, relinkedTo: "racechrono-v3.csv")
        let input = try #require(editor.project.dataInputs.first)
        #expect(input.dataSettings?.settingsSessionID == nil && input.dataSettings?.hasLeftItsSession == true)
        #expect(editor.statusMessage?.contains("which the Logbook does not have") == true)

        // Timed in runs now, and looked for where it is: neither reaches the session.
        let before = try #require(AppLogbook.shared.entry(id: made.id))
        editor.updateInput(input.id, name: "Runs") {
            $0.changeDataSettings {
                $0.lapLine = LapLineSpec(latitude: 45, longitude: -122)
                $0.runFinishLine = LapLineSpec(latitude: 45.00003, longitude: -122)
            }
        }
        try await wait("still compiling") { editor.compileReads == nil }
        editor.syncRunsToLogbook()
        try FileManager.default.removeItem(at: directory.appending(path: "laps.csv"))
        editor.relinkedThroughLogbook = false
        editor.relinkThroughLogbook()
        #expect(AppLogbook.shared.entry(id: made.id) == before)
    }

    @Test func undoGivesARelinkedFileItsSessionBack() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let editor = try await video(of: made, relinkedTo: "racechrono-v3.csv")
        #expect(editor.undoManager?.undoActionName == "Relink Input")
        editor.undoManager?.undo()
        editor.syncFromDocument()
        let settings = try #require(editor.project.dataInputs.first?.dataSettings)
        #expect(settings.logbookEntryID == made.id && !settings.hasLeftItsSession)
    }
}
