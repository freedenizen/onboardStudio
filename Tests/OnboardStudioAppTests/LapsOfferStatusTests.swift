import Foundation
import ProjectModel
import Testing

@testable import OnboardStudioApp

/// What the status line says while a video's file is read both ways, and once it has been (#1099).
@MainActor
@Suite("The status line of a file that takes its session's laps (#1099)", .serialized)
struct LapsOfferStatusTests {
    let videos: VideoComparisonTests

    init() throws { videos = try VideoComparisonTests() }

    /// Keeps the main thread as a slow Mac does: what comes due meanwhile runs after, in the order it came due.
    private func keepTheMainThreadBusy(seconds: Double) { usleep(UInt32(seconds * 1_000_000)) }

    /// The file was read within the half second after which that is said, and the main thread came to neither until
    /// later: the outcome is said, and not that the file is still being read.
    @Test func whatCameOfItIsSaidLast() async throws {
        let entry = try videos.session(nil)
        defer { videos.leaveNothing(entry) }
        let editor = try await videos.video {
            $0.addSessionData(at: URL(fileURLWithPath: entry.file.path), entryID: entry.id)
        }
        let id = try #require(editor.project.dataInputs.first?.id)
        videos.group(editor) {
            editor.updateInput(id, name: "As an Earlier Version Had It") {
                $0.changeDataSettings { $0.followsLogbookLaps = false }
            }
        }
        // The app's own, in which taking the laps makes its step by itself.
        editor.undoManager = UndoManager()
        try await videos.wait("still compiling") {
            editor.compileReads == nil && editor.loaded?.project == editor.project
        }
        let input = try #require(editor.project.input(id))
        await editor.lookForLapsOffer(editor.lapsOfferKey(of: input))
        try #require(editor.offersLogbookLaps(id))

        editor.offerLogbookLaps(id)
        // Both the reading and the wait to say so have begun by the time this goes on.
        await Task.yield()
        keepTheMainThreadBusy(seconds: 1.5)
        try await videos.wait("it was not read") { editor.laps.reading == nil }
        for _ in 0..<5 { await Task.yield() }
        try #require(editor.project.input(id)?.dataSettings?.followsLogbookLaps == true)
        let said = editor.statusMessage ?? "nothing"
        #expect(said.contains("is timed and divided the same in the Logbook"))
    }
}
