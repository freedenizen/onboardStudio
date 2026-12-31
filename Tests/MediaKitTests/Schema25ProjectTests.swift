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

    /// The session in this test's Logbook, with `traffic` marked on it there.
    private func keepSession(of input: Input, traffic: [TrafficSpan]) throws {
        let id = try #require(input.dataSettings?.logbookEntryID)
        var entry = LogbookEntry(
            id: id, file: .init(path: "/nowhere/laps.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil)
        entry.coaching = CoachingSettings(dataInputID: InputID(id), lap: 1, traffic: traffic)
        try files.logbook.save(entry)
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
        // The Logbook marks the other laps' corner instead: that is the session's.
        try keepSession(of: input, traffic: [TrafficSpan(start: 106.6, end: 138.9)])

        let loaded = try await load(project)
        #expect(loaded.sessions[input.id]?.traffic == project.coaching?.traffic && project.coaching?.traffic.count == 1)
        let track = try #require(loaded.coaching[input.id])
        #expect(track.analyses.keys.sorted() == [1, 2, 3])
        #expect(track.analyses[2]?.corners.map { $0.traffic != nil } == [true])
        #expect(track.analyses[2]?.opportunities.isEmpty == true)
        let lost = try #require(track.analyses[3]?.opportunities.first?.corner.timeLost)
        #expect(abs(lost - 1.6538084103868158) < 1e-6 && track.analyses[3]?.opportunities.count == 1)
    }

    /// Drawn as it was, whatever is marked in the Logbook. Without the step in the schema it is not: it would read the
    /// session's marks.
    @Test func theLogbooksMarksDoNotReachIt() async throws {
        let project = try Self.location.load()
        let input = try #require(project.dataInputs.first)
        // With no such session in the Logbook the file's own marks are all there is, as for that build.
        let before = try await load(project)
        try keepSession(of: input, traffic: [])
        let now = try await load(project)
        try await Schema18ProjectTests.expectTheSameFrames(now, as: before)

        var following = project
        for index in following.inputs.indices {
            following.inputs[index].changeDataSettings { $0.legacyOwnTraffic = false }
        }
        let theirs = try await load(following)
        #expect(theirs.sessions[input.id]?.traffic.isEmpty == true)
        #expect(theirs.coaching[input.id]?.analyses[2]?.opportunities.count == 1)
        let drawn = try await Schema18ProjectTests.overlays(ProjectCompiler.compile(theirs), at: 1.2)
        #expect(try await drawn != Schema18ProjectTests.overlays(ProjectCompiler.compile(now), at: 1.2))
    }

    /// A mark made while the video is open is read into the track that was made before it, though nothing else changed.
    @Test func aMarkOfTheSessionsIsReadAgainWithNothingElseChanged() async throws {
        var project = try Self.location.load()
        project.coaching?.traffic = []
        for index in project.inputs.indices {
            project.inputs[index].changeDataSettings { $0.legacyOwnTraffic = false }
        }
        let input = try #require(project.dataInputs.first)
        try keepSession(of: input, traffic: [])
        let first = try await load(project)
        let times = try #require(first.coaching[input.id]?.analyses[2]).then { $0.sessionTimes(of: $0.corners[0]) }
        try keepSession(of: input, traffic: [TrafficSpan(start: times.lowerBound, end: times.upperBound)])
        let again = try await ProjectCompiler.$scopedLogbookDirectory.withValue(files.logbook.directory) {
            try await ProjectCompiler.load(
                project, location: Self.location, reusing: first, globalAttributeMappings: AttributeMappingTable())
        }
        #expect(first.coaching[input.id]?.analyses[2]?.opportunities.count == 1)
        #expect(again.coaching[input.id]?.analyses[2]?.opportunities.isEmpty == true)
    }
}

extension CoachingAnalysis {
    fileprivate func then<T>(_ body: (CoachingAnalysis) -> T) -> T { body(self) }
}
