import CoreGraphics
import CoreVideo
import Foundation
import ProjectModel
import Synchronization
import Testing

@testable import RenderKit

/// A frame is the same whatever else is being drawn (#987): an export's while the preview draws, or two tests'.
///
/// Tests of other suites draw meanwhile, in the same process. They cannot make these fail: overlays are drawn by the
/// compositor or a thumbnail, and pictures with `PixelBuffers.draw`, all in turns, and what they put into a context of
/// their own is opaque or an image, for which Core Graphics does not use its table. It also takes seven translucent
/// colours or more, drawn without a turn, to disturb another drawing. Other test targets are other processes.
@Suite("Drawings on several threads do not disturb each other (#987)")
struct DrawingTurnTests {
    /// Something translucent with soft edges, beside dots of more colours than Core Graphics has room for.
    struct Translucent: OverlayDrawing {
        static func draw(in context: CGContext) {
            for step in 1...12 {
                context.setFillColor(PixelBuffers.color(red: 1, green: 0.6, blue: 0.1, alpha: 0.04 * Double(step)))
                context.fillEllipse(in: CGRect(x: 20.3 * Double(step), y: 120.4, width: 10.6, height: 10.6))
            }
            context.fillRoundedRect(
                CGRect(x: 10.4, y: 10.2, width: 290, height: 86.4), radius: 13,
                color: PixelBuffers.color(red: 1, green: 1, blue: 1, alpha: 0.55))
        }

        func draw(in context: CGContext, size: CGSize, time: Double) { Self.draw(in: context) }
    }

    static func bytes(_ buffer: CVPixelBuffer) -> Data {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return Data() }
        let (row, width) = (CVPixelBufferGetBytesPerRow(buffer), CVPixelBufferGetWidth(buffer) * 4)
        return (0..<CVPixelBufferGetHeight(buffer)).reduce(into: Data()) { data, y in
            data.append(Data(bytes: base + y * row, count: width))
        }
    }

    /// How many of `count` drawings made at once are not as one made alone.
    static func disturbed(_ count: Int = 400, _ draw: @Sendable () throws -> Data) throws -> Int {
        let alone = try draw()
        #expect(Set(alone).count > 10, "nothing was drawn")
        let others = Mutex(0)
        DispatchQueue.concurrentPerform(iterations: count) { _ in
            autoreleasepool {
                if (try? draw()) != alone { others.withLock { $0 += 1 } }
            }
        }
        return others.withLock { $0 }
    }

    /// Each with a compositor of its own, as the preview and an export have.
    @Test func framesOfSeveralCompositorsAreAsOfOne() throws {
        let plan = RenderPlan(
            outputWidth: 320, outputHeight: 180, frameRate: 30, videoLayers: [], overlays: [Translucent()])
        let disturbed = try Self.disturbed {
            Self.bytes(try FrameCompositor(plan: plan).renderFrame(sources: [:], time: 0))
        }
        #expect(disturbed == 0)
    }

    /// A gauge's face is drawn once and kept, so one drawn wrong would be in every frame.
    @Test func whatIsKeptForLaterFramesIsAsWhenDrawnAlone() throws {
        let disturbed = try Self.disturbed {
            let image = RenderCache().image(for: "face", size: CGSize(width: 320, height: 180)) { context, _ in
                Translucent.draw(in: context)
            }
            return try #require(image?.dataProvider?.data) as Data
        }
        #expect(disturbed == 0)
    }

    @Test func aTemplatesPictureIsAsWhenDrawnAlone() throws {
        let template = try #require(ProjectTemplate.builtIn.max { $0.displayObjects.count < $1.displayObjects.count })
        let disturbed = try Self.disturbed(100) {
            try #require(TemplateThumbnail.image(of: template)?.dataProvider?.data) as Data
        }
        #expect(disturbed == 0)
    }

    /// Three that take turn after turn, as other windows' frames do, each get one for every one of a fourth. With a lock
    /// that may be taken again by whoever has just given it up they had 30 to 350, and thousands in a row.
    @Test func whoeverHasWaitedLongestIsNext() {
        let others = Atomic(0)
        let isDone = Atomic(false)
        let threads = DispatchGroup()
        for _ in 0..<3 {
            threads.enter()
            Thread.detachNewThread {
                while !isDone.load(ordering: .relaxed) {
                    DrawingTurn.take {
                        others.add(1, ordering: .relaxed)
                        usleep(100)
                    }
                }
                threads.leave()
            }
        }
        while others.load(ordering: .relaxed) < 10 { usleep(100) }
        let before = others.load(ordering: .relaxed)
        for _ in 0..<200 { DrawingTurn.take {} }
        let each = Double(others.load(ordering: .relaxed) - before) / 200
        isDone.store(true, ordering: .relaxed)
        threads.wait()
        #expect(each < 12, "\(each) turns of the others for each of its own")
    }

    /// A face is drawn into the cache in the middle of a frame.
    @Test func aDrawingWithinADrawingDoesNotWaitForItself() throws {
        let buffer = try PixelBuffers.makeBuffer(width: 32, height: 32)
        try PixelBuffers.draw(into: buffer) { context, size in
            let face = RenderCache().image(for: "face", size: size) { inner, size in
                inner.setFillColor(PixelBuffers.color(red: 1, green: 0, blue: 0))
                inner.fill(CGRect(origin: .zero, size: size))
            }
            RenderCache().drawImage(try #require(face), in: CGRect(origin: .zero, size: size), context: context)
        }
        #expect(PixelBuffers.pixel(in: buffer, x: 16, y: 16) == Pixel(r: 255, g: 0, b: 0, a: 255))
    }
}
