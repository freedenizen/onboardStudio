import CoreGraphics
import CoreVideo
import Foundation
import ProjectModel
import Synchronization
import Testing

@testable import RenderKit
@testable import Scripting

/// A script's drawings take turns with the others (#987), and its running time does not: it may be slow, or never
/// return, and that is for its own video alone.
@Suite("Scripts and the turns other drawings take (#987)")
struct ScriptTurnTests {
    static func plan(_ overlay: any OverlayDrawing) -> RenderPlan {
        RenderPlan(outputWidth: 320, outputHeight: 180, frameRate: 30, videoLayers: [], overlays: [overlay])
    }

    static func script(_ source: String) -> ScriptedRenderer {
        ScriptedRenderer(context: ScriptSession.context(), params: ScriptedParams(source: source))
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

    /// Runs `work` on a thread of its own, and signals what it returns when done.
    static func aside(_ work: @escaping @Sendable () -> Void) -> DispatchSemaphore {
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            work()
            done.signal()
        }
        return done
    }

    /// The script is held up between two of its drawings, until the test lets it go on.
    @Test(arguments: ["background", "frame"]) func aScriptThatDoesNotReturnHoldsUpNoOther(function: String) throws {
        let stuck = Self.script(
            """
            function \(function)(canvas) {
                canvas.fill("rgba(255, 0, 0, 0.5)"); canvas.circle(30, 30, 20);
                console.log("held up");
                canvas.circle(90, 30, 20);
            }
            """)
        let (reached, goOn) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        stuck.engine.onLog { _ in
            reached.signal()
            goOn.wait()
        }
        let itsFrame = Self.aside {
            _ = try? FrameCompositor(plan: Self.plan(stuck)).renderFrame(sources: [:], time: 1)
        }
        // Whatever comes of it, the script goes on in the end.
        var isHeldUp = true
        defer { if isHeldUp { goOn.signal() } }
        try #require(reached.wait(timeout: .now() + 60) == .success, "the script never ran")

        let another = Self.script(ScriptedParams.defaultSource)
        let others = Self.aside {
            _ = try? FrameCompositor(plan: Self.plan(another)).renderFrame(sources: [:], time: 1)
            _ = ProjectTemplate.builtIn.first.flatMap { TemplateThumbnail.image(of: $0) }
        }
        #expect(others.wait(timeout: .now() + 20) == .success, "the others wait for the script")
        #expect(itsFrame.wait(timeout: .now()) == .timedOut, "the script was not held up")

        goOn.signal()
        isHeldUp = false
        #expect(itsFrame.wait(timeout: .now() + 60) == .success)
        #expect(stuck.engine.error == nil)
    }

    /// Other drawings come in between two of a script's, and neither is any different for it.
    @Test func scriptsDrawnAtOnceAreAsDrawnAlone() throws {
        let source = """
            function background(canvas) { dots(canvas, 60); }
            function frame(canvas) { dots(canvas, 20); }
            function dots(canvas, y) {
                for (let i = 1; i <= 12; i++) {
                    canvas.fill("rgba(255, 150, 20, " + 0.05 * i + ")"); canvas.circle(18.3 * i, y + 0.4, 5.3);
                }
                canvas.fill("rgba(255, 255, 255, 0.55)"); canvas.roundRect(10.4, y + 10.2, 220, 22.4, 6);
                canvas.stroke("rgba(20, 90, 255, 0.45)", 3.3); canvas.strokeCircle(200.3, y, 9);
                canvas.text("1:02.34", 20.2, y, { size: 14, color: "rgba(20, 255, 90, 0.35)" });
            }
            """
        @Sendable func drawn() throws -> Data {
            let renderer = Self.script(source)
            let frame = try FrameCompositor(plan: Self.plan(renderer)).renderFrame(sources: [:], time: 1)
            #expect(renderer.engine.error == nil)
            return Self.bytes(frame)
        }
        let alone = try drawn()
        #expect(Set(alone).count > 10, "nothing was drawn")
        let others = Mutex(0)
        DispatchQueue.concurrentPerform(iterations: 300) { _ in
            autoreleasepool { if (try? drawn()) != alone { others.withLock { $0 += 1 } } }
        }
        #expect(others.withLock { $0 } == 0)
    }

    /// Its cost is its own: another's drawing that it waits for is not the script's to answer for.
    @Test func aScriptIsNotChargedForWaiting() throws {
        let engine = Self.script("function frame(canvas) { canvas.rect(0, 0, 10, 10); }").engine
        let context = try #require(
            CGContext(
                data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 40, space: PixelBuffers.colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        nonisolated(unsafe) let page = context
        let (isDrawn, hasBegun) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        let held = DispatchTime.now().uptimeNanoseconds
        DrawingTurn.take {
            Thread.detachNewThread {
                hasBegun.signal()
                engine.drawFrame(
                    into: page, size: CGSize(width: 10, height: 10), time: 0, objectContext: ScriptSession.context())
                isDrawn.signal()
            }
            hasBegun.wait()
            #expect(isDrawn.wait(timeout: .now() + 1) == .timedOut, "drawn in another's turn")
        }
        isDrawn.wait()
        #expect(DispatchTime.now().uptimeNanoseconds - held > 1_000_000_000)
        #expect(engine.averageFrameSeconds > 0 && engine.averageFrameSeconds < 0.5)
    }

    /// What a script draws is noted and drawn some at a time: in its order, each with the colour, width and opacity it
    /// was asked for with, however many there are, and up to where the script fails.
    @Test func whatAScriptDrawsIsDrawnInItsOrder() throws {
        func pixel(_ source: String, x: Int) throws -> Pixel {
            let renderer = Self.script(source)
            let context = try #require(
                CGContext(
                    data: nil, width: 400, height: 10, bitsPerComponent: 8, bytesPerRow: 1600,
                    space: PixelBuffers.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            renderer.engine.drawFrame(
                into: context, size: CGSize(width: 400, height: 10), time: 0, objectContext: ScriptSession.context())
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self) + 5 * 1600 + x * 4
            return Pixel(r: bytes[0], g: bytes[1], b: bytes[2], a: bytes[3])
        }
        let many = """
            function frame(canvas) {
                for (let i = 0; i < 300; i++) {
                    canvas.fill(i % 2 ? "#00ff00" : "#ff0000"); canvas.rect(i, 0, 100, 10);
                }
                canvas.opacity(0); canvas.rect(0, 0, 400, 10); canvas.opacity(1);
                canvas.fill("#0000ff"); canvas.rect(350, 0, 10, 10); canvas.fill("#ffffff");
                nothing();
                canvas.rect(0, 0, 400, 10);
            }
            """
        #expect(try pixel(many, x: 0) == Pixel(r: 255, g: 0, b: 0, a: 255))
        #expect(try pixel(many, x: 101) == Pixel(r: 0, g: 255, b: 0, a: 255))
        #expect(try pixel(many, x: 298) == Pixel(r: 255, g: 0, b: 0, a: 255))
        #expect(try pixel(many, x: 355) == Pixel(r: 0, g: 0, b: 255, a: 255))
    }
}
