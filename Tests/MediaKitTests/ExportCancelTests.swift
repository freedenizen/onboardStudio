import Foundation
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
