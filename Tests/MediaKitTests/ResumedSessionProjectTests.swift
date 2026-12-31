import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #1002, from the project down: a RaceChrono session that was stopped and resumed is the whole
/// day in a new project, and its first outing alone in one saved before, with the laps and the
/// best lap that project's objects have always shown.
///
/// `.archives/resumed-day.rcz` is laid out as the archive that was reported
/// (`Scripts/make-rcz-fixtures.py`): 32 laps over four outings, the quickest in the last.
@Suite("A resumed session in projects (#1002)")
struct ResumedSessionProjectTests {
    static let archive = TrackDayImportTests.fixtures.appending(path: ".archives/resumed-day.rcz")
    static let location = ProjectLocation(URL(fileURLWithPath: "/tmp/x.onboardproj"))

    static let csv = TrackDayImportTests.fixtures.appending(path: ".resumed/racechrono-v3-resumed.csv")

    /// A project with the file, saved at `schema` and opened again.
    func opened(schema: Int, file: URL = Self.archive) throws -> Project {
        let input = Input(
            label: "d", source: MediaReference(path: file.path), kind: .data(DataInputSettings()))
        var project = Project(inputs: [input])
        project.schemaVersion = schema
        return try Project.decode(try project.encoded())
    }

    func load(_ project: Project) async throws -> TelemetrySession {
        let loaded = try await ProjectCompiler.load(
            project, location: Self.location, globalAttributeMappings: .init())
        return try #require(loaded.sessions.values.first)
    }

    @Test func aNewProjectHasTheWholeDay() async throws {
        let session = try await load(try opened(schema: Project.currentSchemaVersion))
        #expect(session.laps.map(\.number) == Array(1...32))
        #expect(session.laps.filter(\.isComplete).count == 28)
        #expect(SessionStats(session: session).bestLap?.number == 30)
        #expect(abs((session[.distance]?.maxValue ?? 0) - 9_387.775) < 0.01)
    }

    /// What was reported, kept: 28 laps listed, eight of them whole, lap 4 the best.
    @Test func aProjectSavedBeforeHasTheFirstOutingAsItDid() async throws {
        let session = try await load(try opened(schema: 20))
        #expect(session.laps.count == 28)
        #expect(session.laps.filter(\.isComplete).map(\.number) == Array(1...8))
        #expect(SessionStats(session: session).bestLap?.number == 4)
        #expect(abs((session.timeRange?.upperBound ?? 0) - 111.2) < 0.01)
        #expect(abs((session[.distance]?.maxValue ?? 0) - 2_661.9) < 0.01)
    }

    /// #1004: the CSV of such a session, whose lap at the stop was the only whole one.
    @Test func theCSVsLapsInANewProjectAndInOneSavedBefore() async throws {
        let now = try await load(try opened(schema: Project.currentSchemaVersion, file: Self.csv))
        #expect(now.laps.filter(\.isComplete).map(\.number) == [1, 2, 3, 5, 6, 7])
        #expect(SessionStats(session: now).bestLap?.number == 6)
        let before = try await load(try opened(schema: 24, file: Self.csv))
        #expect(before.laps.filter(\.isComplete).map(\.number) == [4])
        #expect(SessionStats(session: before).bestLap?.number == 4)
    }
}
