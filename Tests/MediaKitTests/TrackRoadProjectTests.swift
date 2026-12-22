import CoreVideo
import Foundation
import ProjectModel
import RenderKit
import TelemetryKit
import Testing

@testable import MediaKit

/// `Tests/Fixtures/track-road.onboardproj` as `onboard render` and an export draw it (#918): the road from
/// the edges in the project, with nothing asked of a track library.
@Suite("A project's road, rendered (#918)")
struct TrackRoadProjectTests {
    static let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/track-road.onboardproj")

    /// How many of a frame's pixels are the fixture's tarmac.
    static func tarmac(_ change: (inout Project) -> Void = { _ in }) async throws -> Int {
        let location = ProjectLocation(project)
        var opened = try location.load()
        // The video is beside the point, and reading one needs more than this does.
        opened.inputs.removeAll { $0.dataSettings == nil }
        change(&opened)
        let loaded = try await ProjectCompiler.load(opened, location: location)
        let plans = ProjectCompiler.timedPlans(
            for: loaded, trackIDs: [:], sourceTransforms: { _ in [:] }, orientationChanges: [], duration: 3)
        let frame = try FrameCompositor(plan: try #require(plans.first).plan).renderFrame(sources: [:], time: 1)
        var count = 0
        for y in 0..<CVPixelBufferGetHeight(frame) {
            for x in 0..<CVPixelBufferGetWidth(frame) {
                let pixel = PixelBuffers.pixel(in: frame, x: x, y: y)
                if abs(Int(pixel.r) - 0x33) < 4, abs(Int(pixel.g) - 0x36) < 4, abs(Int(pixel.b) - 0x3B) < 4 {
                    count += 1
                }
            }
        }
        return count
    }

    @Test func theRoadIsDrawnFromTheProjectAlone() async throws {
        // 12 m of road and 28 m along one straight, at about 1.05 pixels to a metre.
        let drawn = try await Self.tarmac()
        #expect((15_000...25_000).contains(drawn), "\(drawn) pixels of road")
        #expect(
            try await Self.tarmac { project in
                for index in project.inputs.indices {
                    guard case .data(var settings) = project.inputs[index].kind else { continue }
                    settings.trackEdges = nil
                    project.inputs[index].kind = .data(settings)
                }
            } == 0, "no edges, no road")
    }

    /// Taking the circuit's edges changes what is drawn and not what is read: no file is read again.
    @Test func takingEdgesReadsNoFileAgain() throws {
        let project = try ProjectLocation(Self.project).load()
        let data = try #require(project.dataInputs.first)
        let before = ProjectCompiler.LoadedProject(
            project: project, location: ProjectLocation(Self.project), sessions: [:], mediaInfo: [:])
        func unchanged(_ change: (inout DataInputSettings) -> Void) throws -> Bool {
            var settings = try #require(data.dataSettings)
            change(&settings)
            var input = data
            input.kind = .data(settings)
            return ProjectCompiler.isUnchanged(
                input, in: project, since: before, global: AttributeMappingTable())
        }
        #expect(try unchanged { $0.trackEdges = nil })
        #expect(try !unchanged { $0.smoothingSeconds = 2 })
    }
}
