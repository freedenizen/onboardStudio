import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

// What a Corner Callout reads after the speed is mapped another way for the whole video, or for every session (#988).
// Neither is part of a data file's own settings, and neither moves its laps.
extension VideoMappingReadingTests {
    enum Level: CaseIterable { case video, settings }

    private func callout(of input: InputID) -> DisplayObject {
        DisplayObject(label: "C", inputID: input, frame: .full, kind: .cornerCallout(CornerCalloutParams()))
    }

    private func top(_ profile: LapProfile?) throws -> Double { try #require(profile?.channels[.speed]?.max()) }

    private func slowest(_ track: CoachingTrack?) throws -> Double {
        try #require(track?.analyses[2]?.corners.map(\.lap.minimumSpeed).min())
    }

    @Test(arguments: Level.allCases)
    func aCalloutIsReadAgainWithTheSpeed(level: Level) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let own = AttributeMappingTable(["throttle": AttributeMapping(displayUnit: "%")])
        let input = data(try session("red.csv", car: "Red"), copy: nil, own: own)
        var project = Project(inputs: [input], displayObjects: [callout(of: input.id)])
        let before = try await load(project)
        let slow = try (top(before.coaching[input.id]?.reference), slowest(before.coaching[input.id]))

        if level == .video { project.settings.attributeMappings = Self.metres }
        let after = try await load(project, reusing: before, settings: level == .settings ? Self.metres : Self.none)
        #expect(try near(top(input, in: after), top(input, in: before) / Self.mph), "the file is read again")
        #expect(after.sessions[input.id]?.laps == before.sessions[input.id]?.laps, "with the same laps")
        #expect(try near(top(after.coaching[input.id]?.reference), slow.0 / Self.mph))
        #expect(try near(slowest(after.coaching[input.id]), slow.1 / Self.mph))
    }

    /// The lap it is read against is another file's, which alone is read another way: the first has a speed of its own.
    @Test func aCalloutIsReadAgainWithTheOtherFilesSpeed() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = data(try session("red.csv", car: "Red"), copy: nil, own: Self.kilometres)
        let other = data(try session("blue.csv", car: "Blue"), copy: nil)
        var project = Project(inputs: [input, other], displayObjects: [callout(of: input.id)])
        project.coaching = CoachingSettings(
            dataInputID: input.id, reference: .otherInput(dataInputID: other.id, lap: 1))
        let before = try await load(project)
        let slow = try top(before.coaching[input.id]?.reference)
        project.settings.attributeMappings = Self.metres
        let after = try await load(project, reusing: before)
        #expect(try near(top(input, in: after), top(input, in: before)), "its own is as it was")
        #expect(try near(top(after.coaching[input.id]?.reference), slow / Self.mph))
    }
    /// An edit that reads no file again keeps the coaching it had: working it out costs a moment on every edit.
    @Test func aCalloutIsKeptWhileItsFilesAre() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = data(try session("red.csv", car: "Red"), copy: nil)
        var project = Project(inputs: [input], displayObjects: [callout(of: input.id)])
        var before = try await load(project)
        let session = try #require(before.sessions[input.id])
        before.coaching[input.id] = CoachingTrack.make(session: session, reference: .sessionBest, phrase: "as kept")
        project.displayObjects[0].label = "Another name"
        project.settings.attributeMappings = AttributeMappingTable([Self.speed: AttributeMapping(displayUnit: "km/h")])
        #expect(try await load(project, reusing: before).coaching[input.id]?.referencePhrase == "as kept")
    }
}
