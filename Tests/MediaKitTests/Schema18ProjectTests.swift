import AVFoundation
import CoreVideo
import Foundation
import ProjectModel
import RenderKit
import Testing

@testable import MediaKit

/// `Tests/Fixtures/schema-18.onboardproj`, written by the build before a clip could follow the Logbook
/// (#930), compiles to what that build made of it: decoded without the migration it is that build's
/// reading, and the two are the same composition and draw the same frames.
@Suite("A project saved at schema 18, compiled (#930)")
struct Schema18ProjectTests {
    static let location = ProjectLocation(
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/schema-18.onboardproj"))

    /// Where each stretch of each track is taken from and put.
    static func cuts(_ compiled: CompiledComposition) -> [CMTimeRange] {
        compiled.composition.tracks.flatMap { $0.segments.flatMap { [$0.timeMapping.source, $0.timeMapping.target] } }
    }

    /// Every ninth pixel of the overlays at `time`.
    static func overlays(_ compiled: CompiledComposition, at time: Double) throws -> [[UInt8]] {
        let plan = try #require(compiled.plans.last { $0.start <= time }).plan.overlayOnly(background: .black)
        let frame = try FrameCompositor(plan: plan).renderFrame(sources: [:], time: time)
        return stride(from: 0, to: CVPixelBufferGetHeight(frame), by: 9).flatMap { y in
            stride(from: 0, to: CVPixelBufferGetWidth(frame), by: 9).map { x in
                let pixel = PixelBuffers.pixel(in: frame, x: x, y: y)
                return [pixel.r, pixel.g, pixel.b]
            }
        }
    }

    @Test func itIsCutAndDrawnAsItWas() async throws {
        let before = try JSONDecoder().decode(Project.self, from: try Data(contentsOf: Self.location.jsonURL))
        let now = try Self.location.load()
        #expect(before.schemaVersion == 18 && now.schemaVersion == Project.currentSchemaVersion)
        #expect(!ProjectCompiler.needsRecompile(from: before, to: now))

        let old = try await ProjectCompiler.compile(try await ProjectCompiler.load(before, location: Self.location))
        let new = try await ProjectCompiler.compile(try await ProjectCompiler.load(now, location: Self.location))
        #expect(Self.cuts(new) == Self.cuts(old) && Self.cuts(new).count >= 4)
        #expect(new.duration == old.duration && new.trackIDs == old.trackIDs)
        #expect(new.plans.map(\.start) == old.plans.map(\.start))
        #expect(new.plans.map(\.plan.videoLayers) == old.plans.map(\.plan.videoLayers))
        for time in [0.3, 1.2] {
            let drawn = try Self.overlays(new, at: time)
            #expect(try drawn == Self.overlays(old, at: time), "at \(time)")
            #expect(Set(drawn).count > 10, "nothing was drawn at \(time)")
        }
    }

    /// The link is no part of what is drawn: with one or without, the project is the same composition.
    @Test func aLinkAloneChangesNoRender() throws {
        let project = try Self.location.load()
        var linked = project
        linked.inputs[0].logbookClip = LogbookClipLink(clipID: UUID(), sessionID: UUID())
        #expect(linked != project && !ProjectCompiler.needsRecompile(from: project, to: linked))
    }

    /// A new blank video given the same clips, data and overlays is the same composition as the saved one:
    /// nothing of a new project differs until something in it follows the Logbook.
    @Test func aNewProjectWithTheSameFilesIsTheSame() async throws {
        let before = try JSONDecoder().decode(Project.self, from: try Data(contentsOf: Self.location.jsonURL))
        var fresh = Project()
        #expect(fresh.schemaVersion == Project.currentSchemaVersion)
        fresh.inputs = before.inputs
        fresh.displayObjects = before.displayObjects
        #expect(fresh.inputs.allSatisfy { $0.logbookClip == nil })
        #expect(!ProjectCompiler.needsRecompile(from: before, to: fresh))

        let old = try await ProjectCompiler.compile(try await ProjectCompiler.load(before, location: Self.location))
        let new = try await ProjectCompiler.compile(try await ProjectCompiler.load(fresh, location: Self.location))
        #expect(Self.cuts(new) == Self.cuts(old) && new.duration == old.duration)
        #expect(new.plans.map(\.plan.videoLayers) == old.plans.map(\.plan.videoLayers))
        #expect(try Self.overlays(new, at: 0.3) == Self.overlays(old, at: 0.3))
    }
}
