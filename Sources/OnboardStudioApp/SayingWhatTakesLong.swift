import Foundation

/// Runs `say` once what goes on has taken long enough to wonder about, half a second, unless the task this gives was
/// cancelled by then: whoever waits cancels it as soon as the outcome is there, and says that.
///
/// Cancelling ends the wait, and does nothing to one that is over. With the main thread busy as the half second runs
/// out, the outcome can be said first, and was then written over for good (#1099, #1100). So it is asked again here,
/// with nothing between the answer and `say`.
@MainActor
func sayIfItTakesLong(_ say: @escaping @MainActor () -> Void) -> Task<Void, Never> {
    Task {
        try? await Task.sleep(for: .milliseconds(500))
        if !Task.isCancelled { say() }
    }
}
