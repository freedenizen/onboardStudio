import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A video with laps of its own, of a session another video has put in runs, or back in laps (#1014). Which of the two
/// it is timed in is its own; the session's is not to change because the video is opened.
@Suite("An old video leaves its session's runs alone (#1014)", .serialized)
struct OldVideoRunsTests {
    let files = FileTimingTests()
    var logbook: Logbook { files.logbook }

    /// The course, entered in the Logbook in runs between the lines its file recorded, and a video of it between
    /// `lines`.
    func video(between lines: (RunLines) -> RunLines?) async throws -> (entry: LogbookEntry, project: Project) {
        let entry = try await files.add(RunImportTests.vbo)
        let own = lines(try #require(entry.runLines))
        var settings = DataInputSettings(lapLine: own?.start ?? entry.runLines?.start, runFinishLine: own?.finish)
        (settings.importerID, settings.logbookEntryID) = (entry.file.importerID, entry.id)
        let input = Input(label: "d", source: MediaReference(path: entry.file.path), kind: .data(settings))
        return (entry, Project(inputs: [input]))
    }

    static func moved(_ lines: RunLines) -> RunLines {
        var lines = lines
        lines.finish.halfWidthMeters += 5
        return lines
    }

    /// The video on screen, as the editor has it after each compile.
    struct Editor {
        var project: Project
        let logbook: Logbook

        /// Returns whether the session was written.
        mutating func compile() throws -> Bool {
            var sessions: [InputID: TelemetrySession] = [:]
            for input in project.dataInputs {
                sessions[input.id] = try ProjectCompiler.importData(
                    at: URL(fileURLWithPath: input.source.path), settings: #require(input.dataSettings))
            }
            return ProjectLogbook.keepRuns(of: project, read: sessions, in: logbook)
        }
    }

    /// Nothing is changed in the video: it is timed in laps, or by another finish.
    @Test(arguments: [false, true])
    func openingItChangesNothing(hasRuns: Bool) async throws {
        defer { files.forget() }
        let (entry, project) = try await video { hasRuns ? Self.moved($0) : nil }
        var editor = Editor(project: project, logbook: logbook)
        #expect(try !editor.compile())
        editor.project.details.event = "Again"
        #expect(try !editor.compile())
        let now = try #require(logbook.entry(id: entry.id))
        #expect(now.runLines == entry.runLines && now.laps == entry.laps && now.bestLap == entry.bestLap)
    }
}
