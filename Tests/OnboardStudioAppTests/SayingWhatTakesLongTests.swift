import Testing

@testable import OnboardStudioApp

/// What is said only where something takes long (#1099, #1100).
@MainActor
@Suite("A line for what takes long")
struct SayingWhatTakesLongTests {
    private final class Line { var text: String? }

    @Test func itIsSaidOfWhatGoesOn() async {
        let line = Line()
        await sayIfItTakesLong { line.text = "Reading…" }.value
        #expect(line.text == "Reading…")
    }

    /// The outcome is there when the half second is over and the main thread has not come to say so yet.
    @Test func itIsNotSaidAfterTheOutcome() async {
        let line = Line()
        let notice = sayIfItTakesLong { line.text = "Reading…" }
        await Task.yield()
        MainThread.keepBusy()
        notice.cancel()
        line.text = "Read."
        await notice.value
        #expect(line.text == "Read.")
    }
}
