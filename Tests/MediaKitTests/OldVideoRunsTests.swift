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
        var project: Project { didSet { agreed.look(at: project) } }
        let logbook: Logbook
        let tracks: TrackLibrary
        var agreed = RunAgreements()

        init(project: Project, logbook: Logbook, tracks: TrackLibrary? = nil) {
            (self.project, self.logbook) = (project, logbook)
            self.tracks = tracks ?? TrackLibrary(directory: logbook.directory.appending(path: "Tracks"))
            agreed.look(at: project)
        }

        func read() throws -> ProjectCompiler.LoadedProject {
            var sessions: [InputID: TelemetrySession] = [:]
            for input in project.dataInputs {
                sessions[input.id] = try ProjectCompiler.importData(
                    at: URL(fileURLWithPath: input.source.path), settings: #require(input.dataSettings))
            }
            let location = ProjectLocation(logbook.directory.appending(path: "x.onboardproj"))
            return .init(project: project, location: location, sessions: sessions, mediaInfo: [:])
        }

        /// Returns whether the session was written.
        mutating func compile(_ loaded: ProjectCompiler.LoadedProject? = nil) throws -> Bool {
            let loaded = try loaded ?? read()
            let due = loaded.runsToReadAsRecorded(agreed: agreed, in: logbook)
            return ProjectLogbook.keepRuns(
                of: project, read: loaded, recorded: loaded.asRecorded(due), agreed: &agreed, in: logbook,
                tracks: tracks)
        }

        mutating func place(_ lines: RunLines?) {
            project.inputs[0].changeDataSettings { $0.runFinishLine = lines?.finish }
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
    /// What the driver changes in it goes to the session as before, and so does the Undo of it.
    @Test func whatIsChangedInItReachesTheSession() async throws {
        defer { files.forget() }
        let (entry, project) = try await video { _ in nil }
        let lines = try #require(entry.runLines)
        var editor = Editor(project: project, logbook: logbook)
        #expect(try !editor.compile())
        editor.place(Self.moved(lines))
        #expect(try editor.compile())
        #expect(logbook.entry(id: entry.id)?.runLines == Self.moved(lines))
        #expect(try !editor.compile())
        editor.place(nil)
        #expect(try editor.compile())
        let now = try #require(logbook.entry(id: entry.id))
        #expect(!now.isRuns && now.laps.count != entry.laps.count)
        // Changed to what the session has already, there is nothing to write.
        var same = Editor(project: project, logbook: logbook)
        try logbook.save(entry)
        same.place(lines)
        #expect(try !same.compile())
        same.place(nil)
        #expect(try same.compile())
    }

    /// A line placed before the file was first read, or while it was being read by the one before.
    @Test func aLinePlacedWhileTheFileIsReadWaitsForTheNextReading() async throws {
        defer { files.forget() }
        let (entry, project) = try await video { _ in nil }
        var editor = Editor(project: project, logbook: logbook)
        let old = try editor.read()
        editor.place(Self.moved(try #require(entry.runLines)))
        #expect(try !editor.compile(old))
        #expect(logbook.entry(id: entry.id) == entry)
        #expect(try editor.compile())
        let now = try #require(logbook.entry(id: entry.id))
        #expect(now.isRuns && now.laps.map(\.number) == [1, 2, 3])
    }

    /// The Logbook's laps are taken for the video, and Undo gives it back its own.
    @Test func neitherTakingTheLogbooksLapsNorUndoingItWritesThere() async throws {
        defer { files.forget() }
        let (entry, project) = try await video { _ in nil }
        var editor = Editor(project: project, logbook: logbook)
        #expect(try !editor.compile())
        let setup = try #require(SessionLapSetup(of: entry, definition: nil))
        editor.project.inputs[0].changeDataSettings {
            $0.followsLogbookLaps = true
            $0.takeLaps(setup)
        }
        #expect(try !editor.compile())
        editor.project = project
        #expect(try !editor.compile())
        #expect(logbook.entry(id: entry.id) == entry)
    }
}
