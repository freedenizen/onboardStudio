import AppKit
import Importers
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

// A data file relinked to another drive leaves its session, and the session keeps what it has (#993).
extension VideoComparisonTests {
    private func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/\(name)")
    }

    /// The session as the Logbook has it, but for the weather, which the app looks up for a new one in its own time and
    /// saves, and when it was last saved.
    private func kept(_ made: LogbookEntry) throws -> LogbookEntry {
        var kept = try #require(AppLogbook.shared.entry(id: made.id))
        (kept.conditions, kept.weatherLookedUp, kept.modified) = (made.conditions, made.weatherLookedUp, made.modified)
        return kept
    }

    /// A video of the session, its data file pointed at the fixture `name`, once that has been read; and what that data
    /// file was before.
    private func video(of entry: LogbookEntry, relinkedTo name: String) async throws -> (EditorModel, was: Input) {
        let editor = try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
        let input = try #require(editor.project.dataInputs.first)
        #expect(input.dataSettings?.logbookEntryID == entry.id)
        // The choice is entered after the files were compared, in no group of the test's.
        editor.undoManager?.groupsByEvent = true
        editor.relink(input, to: fixture(name))
        try await wait("not relinked") {
            editor.project.dataInputs.first?.source != input.source && editor.compileReads == nil
                && editor.sessions[input.id] != nil
        }
        return (editor, input)
    }

    @Test func aFileRelinkedToAnotherDriveLeavesItsSessionAsItWas() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let (editor, _) = try await video(of: made, relinkedTo: "racechrono-v3.csv")
        let input = try #require(editor.project.dataInputs.first)
        #expect(input.dataSettings?.settingsSessionID == nil && input.dataSettings?.hasLeftItsSession == true)
        #expect(editor.statusMessage?.contains("goes with no session in the Logbook") == true)

        // Timed in runs now, and looked for where it is: neither reaches the session.
        let before = try kept(made)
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
        #expect(try kept(made) == before)
    }

    @Test func undoGivesARelinkedFileItsSessionBack() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let (editor, was) = try await video(of: made, relinkedTo: "racechrono-v3.csv")
        let now = try #require(editor.project.dataInputs.first)
        #expect(was.dataSettings?.followsLogbookLaps == true && now.dataSettings?.followsLogbookLaps == false)
        #expect(editor.undoManager?.undoActionName == "Relink Input")
        editor.undoManager?.undo()
        editor.syncFromDocument()
        // The file, the session, and all that it follows of it.
        #expect(editor.project.dataInputs.first == was)
        editor.undoManager?.redo()
        editor.syncFromDocument()
        #expect(editor.project.dataInputs.first == now)
    }

    @Test func aFileRelinkedToAnotherSessionsGoesWithThat() async throws {
        let made = try session(nil)
        let url = fixture("racechrono-v3.csv")
        let other = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racechrono-csv", circuitID: nil)
        try AppLogbook.shared.save(other)
        LogbookModel.shared.reload()
        defer { leaveNothing(made, other) }
        let before = try kept(made)
        let (editor, was) = try await video(of: made, relinkedTo: "racechrono-v3.csv")
        let settings = try #require(editor.project.dataInputs.first?.dataSettings)
        #expect(settings.logbookEntryID == other.id && !settings.hasLeftItsSession)
        // Nothing times that session, and the laps of the drive before are not its.
        #expect(!settings.followsLogbookLaps)
        #expect(editor.statusMessage?.contains("now goes with a session in the Logbook") == true)
        #expect(try kept(made) == before)
        #expect(AppLogbook.shared.entry(id: other.id)?.runLines == other.runLines)
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(editor.project.dataInputs.first == was)
    }
}
