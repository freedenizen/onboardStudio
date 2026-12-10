import CoreGraphics
import Foundation
import RenderKit
import Testing

@testable import MediaKit
@testable import ProjectModel

extension ExporterTests {
    /// What an export to `output` has in its folder: the file, and the copy the writer works
    /// through beside it (`<name>.sb-…`).
    static func leftovers(of output: URL) -> [String] {
        let folder = output.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(output.lastPathComponent) }
    }

    /// Whether the folder comes to hold nothing of `output` within `limit`, and then holds nothing
    /// for `quiet` on end.
    ///
    /// One look that finds nothing does not say a cancelled export has tidied up: the job stops on
    /// its own task, and until it has opened its writer there is nothing to find either. A look
    /// then, and another as the files appeared, failed the cancelled export's test on CI for a job
    /// that removed them a moment later (#737).
    static func staysGone(
        _ output: URL, for quiet: Duration = .seconds(2), within limit: Duration = .seconds(30)
    ) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        var emptySince: ContinuousClock.Instant?
        while clock.now < deadline {
            if leftovers(of: output).isEmpty {
                let since = emptySince ?? clock.now
                emptySince = since
                if clock.now - since >= quiet { return true }
            } else {
                emptySince = nil
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// The Cancel a user presses lands part-way, with frames in the file. The job has taken away
    /// what it wrote by the time it ends: there is nothing to wait for, so nothing is waited for
    /// here (#663, #737).
    @Test func anExportCancelledPartWayHasTidiedUpWhenItEnds() async throws {
        let output = MediaFixtures.temporaryOutput("partway")
        defer { ExportJob.removePartial(output) }
        let compiled = try await CompositionBuilder.build(
            videos: [VideoInputSpec(url: try MediaFixtures.video)], overlays: [], outputWidth: 640, outputHeight: 360,
            frameRate: 30)
        let settings = ExportSettings(width: 640, height: 360, frameRate: 30, videoBitrate: 2_000_000)
        let export = SelfCancelling()
        let job = try ExportJob(
            compiled: compiled, settings: settings, range: nil, outputURL: output,
            onProgress: { if $0.framesWritten >= 3 { export.cancel() } })
        let task = export.start { try await job.run() }
        let error = await #expect(throws: ExportError.self) { try await task.value }
        #expect(error?.description == ExportError.cancelled.description)
        #expect(Self.leftovers(of: output).isEmpty, "\(Self.leftovers(of: output))")
    }
}

/// Starts a task that its own work can cancel. The lock is held while the task is made, so a
/// `cancel()` from the work's first step waits until there is a task to cancel: the cancel lands
/// at the step that asked for it, on any machine.
final class SelfCancelling: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Error>?

    func start(_ work: @escaping @Sendable () async throws -> Void) -> Task<Void, Error> {
        lock.withLock {
            let made = Task { try await work() }
            task = made
            return made
        }
    }

    func cancel() { lock.withLock { task }?.cancel() }
}

extension ExporterTests {
    /// A Cancel that lands while the pump is inside `copyNextSampleBuffer()` must not take the
    /// reader away from under it: stopping it there crashed the app in AVFoundation (#816). The
    /// overlay cancels the export from inside the drawing of the frame the pump is waiting for —
    /// the first, before the reader has read ahead, or a later one — and holds that frame, so the
    /// cancel lands mid-copy on any machine rather than by luck. Without the fix such a cancel
    /// sometimes crashes the process and otherwise leaves the reader stopped mid-sample, so the
    /// test holds the job to the condition — no block is inside a sample when the reader and
    /// writer are stopped — and fails every time rather than some of the time.
    @Test(arguments: [1, 2, 4, 9])
    func anExportCancelledMidFrameWaitsForTheFrame(cancellingAtFrame frame: Int) async throws {
        for attempt in 0..<3 {
            let output = MediaFixtures.temporaryOutput("midframe-\(frame)-\(attempt)")
            defer { ExportJob.removePartial(output) }
            let export = SelfCancelling()
            let overlay = CancellingOverlay(atFrame: frame) { export.cancel() }
            let compiled = try await CompositionBuilder.build(
                videos: [VideoInputSpec(url: try MediaFixtures.video)], overlays: [overlay], outputWidth: 1920,
                outputHeight: 1080, frameRate: 30)
            let settings = ExportSettings(width: 1920, height: 1080, frameRate: 30, videoBitrate: 8_000_000)
            // The job is let go once it has thrown, as the app lets it go, while the held frame is
            // still being drawn.
            do {
                let job = try ExportJob(
                    compiled: compiled, settings: settings, range: nil, outputURL: output, onProgress: { _ in })
                let task = export.start { try await job.run() }
                let error = await #expect(throws: ExportError.self) { try await task.value }
                #expect(error?.description == ExportError.cancelled.description)
                #expect(!job.stoppedMidSample, "the reader was stopped under a pump that was using it")
                #expect(Self.leftovers(of: output).isEmpty, "\(Self.leftovers(of: output))")
            }
            // Nothing comes back once the held frame is let go.
            overlay.waitUntilReleased()
            try await Task.sleep(for: .milliseconds(100))
            #expect(Self.leftovers(of: output).isEmpty, "\(Self.leftovers(of: output))")
        }
    }
}

/// An overlay that cancels the export from inside the drawing of frame `atFrame`, then holds that
/// frame for a moment: the pump is inside `copyNextSampleBuffer()` waiting for it.
final class CancellingOverlay: OverlayDrawing, @unchecked Sendable {
    private let lock = NSLock()
    private var drawn = 0
    private let atFrame: Int
    private let cancel: @Sendable () -> Void
    private let released = DispatchSemaphore(value: 0)

    init(atFrame: Int, cancel: @escaping @Sendable () -> Void) {
        self.atFrame = atFrame
        self.cancel = cancel
    }

    func draw(in context: CGContext, size: CGSize, time: Double) {
        let isTheFrame: Bool = lock.withLock {
            drawn += 1
            return drawn == atFrame
        }
        guard isTheFrame else { return }
        cancel()
        Thread.sleep(forTimeInterval: 0.3)
        released.signal()
    }

    /// Waits for the held frame to be let go; a frame that was never drawn does not hold the test.
    func waitUntilReleased() { _ = released.wait(timeout: .now() + 5) }
}
