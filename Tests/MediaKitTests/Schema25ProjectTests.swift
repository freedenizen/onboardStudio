import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// `Tests/Fixtures/schema-25.onboardproj`, written by the build before a video read the traffic marks of its session in
/// the Logbook (#937): laps read against the rolling lap, with a corner of the lap in the picture marked as traffic in
/// the video, a Corner Callout that says so, and a plan for next time.
@Suite("A project saved at schema 25, compiled (#937)", .serialized)
struct Schema25ProjectTests {
    static let location = ProjectLocation(TrackDayImportTests.fixtures.appending(path: "schema-25.onboardproj"))
    let files = FileTimingTests()

    /// With the Logbook of this test, and never the user's.
    private func load(_ project: Project) async throws -> ProjectCompiler.LoadedProject {
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(files.logbook.directory) {
            try await ProjectCompiler.$scopedTrackLibrary.withValue(files.tracks) {
                let loaded = try await ProjectCompiler.load(
                    project, location: Self.location, globalAttributeMappings: AttributeMappingTable())
                #expect(loaded.problems.isEmpty)
                return loaded
            }
        }
    }

    /// The numbers were printed by the build at schema 25 (main at 4b57e739). The fixture's data is invented.
    @Test func itIsReadWithItsOwnMarksAsThatBuildReadIt() async throws {
        let text = try String(contentsOf: Self.location.jsonURL, encoding: .utf8)
        #expect(text.contains("\"schemaVersion\" : 25") && !text.contains("legacyOwnTraffic"))
        let project = try Self.location.load()
        #expect(project.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 26)
        #expect(project.dataInputs.allSatisfy { $0.dataSettings?.legacyOwnTraffic == true })
        #expect(project.plan?.experiments.isEmpty == false && project.coaching?.reference == .fastestRolling)
        let input = try #require(project.dataInputs.first)
        let loaded = try await load(project)
        #expect(loaded.sessions[input.id]?.traffic == project.coaching?.traffic && project.coaching?.traffic.count == 1)
        let track = try #require(loaded.coaching[input.id])
        #expect(track.analyses.keys.sorted() == [1, 2, 3])
        #expect(track.analyses[2]?.corners.map { $0.traffic != nil } == [true])
        #expect(track.analyses[2]?.opportunities.isEmpty == true)
        let lost = try #require(track.analyses[3]?.opportunities.first?.corner.timeLost)
        #expect(abs(lost - 1.6538084103868158) < 1e-6 && track.analyses[3]?.opportunities.count == 1)
    }

    /// Drawn as it was, whatever is marked on the session. Without the step in the schema it is not, where the video
    /// had no mark: it would take the session's.
    @Test func theLogbooksMarksDoNotReachIt() async throws {
        let project = try Self.location.load()
        var asked = project
        #expect(asked.followTraffic { _ in [TrafficSpan(start: 106.6, end: 138.9)] }.isEmpty && asked == project)

        var root = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: Self.location.jsonURL)) as? [String: Any])
        var coaching = try #require(root["coaching"] as? [String: Any])
        let marks = try #require(project.coaching?.traffic)
        coaching["traffic"] = [Any]()
        root["coaching"] = coaching
        let unmarked = try Project.decode(JSONSerialization.data(withJSONObject: root))
        let drawn = try await load(unmarked)
        #expect(drawn.coaching[drawn.project.dataInputs[0].id]?.analyses[2]?.opportunities.count == 1)
        var pinned = unmarked
        _ = pinned.followTraffic { _ in marks }
        try await Schema18ProjectTests.expectTheSameFrames(load(pinned), as: drawn)

        var following = Self.new(unmarked)
        #expect(!following.followTraffic { _ in marks }.isEmpty)
        let theirs = try await Schema18ProjectTests.overlays(ProjectCompiler.compile(load(following)), at: 1.2)
        #expect(try await theirs != Schema18ProjectTests.overlays(ProjectCompiler.compile(drawn), at: 1.2))
    }

    /// As a video made now has its files.
    private static func new(_ project: Project) -> Project {
        var project = project
        for index in project.inputs.indices { project.inputs[index].changeDataSettings { $0.legacyOwnTraffic = false } }
        return project
    }

    /// A video made since is drawn with the marks in its file where the Logbook has no such session: on another Mac, by
    /// `onboard render`, or once the session was removed.
    @Test func aNewVideoIsDrawnAsItWasWithoutTheLogbook() async throws {
        let old = try Self.location.load()
        let marks = try #require(old.coaching?.traffic)
        var project = Self.new(old)
        project.coaching?.traffic = []
        _ = project.followTraffic { _ in marks }
        #expect(files.logbook.entries().isEmpty)
        let saved = try await load(Project.decode(project.encoded()))
        let input = try #require(project.dataInputs.first)
        #expect(saved.sessions[input.id]?.traffic == marks)
        #expect(saved.coaching[input.id]?.analyses[2]?.opportunities.isEmpty == true)
        try await Schema18ProjectTests.expectTheSameFrames(saved, as: load(old))
    }

    /// Marked while the video is open, a corner has no file read again, and what was made of the laps before it is made anew.
    @Test func aMarkIsReadWithNoFileReadAgain() async throws {
        var project = Self.new(try Self.location.load())
        project.coaching?.traffic = []
        let input = try #require(project.dataInputs.first)
        let first = try await load(project)
        let times = try #require(first.coaching[input.id]?.analyses[2]).then { $0.sessionTimes(of: $0.corners[0]) }
        let before = project
        _ = project.followTraffic { _ in [TrafficSpan(start: times.lowerBound, end: times.upperBound)] }
        #expect(!ProjectCompiler.needsRecompile(from: before, to: project))
        for file in project.dataInputs {
            #expect(ProjectCompiler.isUnchanged(file, in: project, since: first, global: AttributeMappingTable()))
        }
        let marked = project
        let again = try await ProjectCompiler.$scopedLogbookDirectory.withValue(files.logbook.directory) {
            try await ProjectCompiler.load(
                marked, location: Self.location, reusing: first, globalAttributeMappings: AttributeMappingTable())
        }
        #expect(first.coaching[input.id]?.analyses[2]?.opportunities.count == 1)
        #expect(again.coaching[input.id]?.analyses[2]?.opportunities.isEmpty == true)
    }
}

extension CoachingAnalysis {
    fileprivate func then<T>(_ body: (CoachingAnalysis) -> T) -> T { body(self) }
}
