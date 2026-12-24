import Foundation
import MediaKit
import ProjectModel

// MARK: - Clip times read again (#971)

extension LogbookModel {
    /// After every reload: the clips whose time an earlier build cut off to the second, read again
    /// from their files off the main thread, so a clip placed by its camera's clock is where the
    /// editor puts it. Bookkeeping, not an edit: no step of Undo, and each day is written once. Each
    /// clip is tried once a run; one whose file is not at hand, or now says another time, stays as
    /// it is and is tried again at the next launch.
    func readClipTimesAgain() {
        let due = days.flatMap(\.clips).filter { $0.hasTimeCutOff && !clipTimesAttempted.contains($0.id) }
        guard !due.isEmpty else { return }
        clipTimesAttempted.formUnion(due.map(\.id))
        let logbook = AppLogbook.shared
        Task { @MainActor in
            let times = await Task.detached(priority: .utility) { await ClipMatcher.timesReadAgain(of: due) }.value
            // Written here, on the main actor, as every edit is: neither can overwrite the other.
            guard let written = try? logbook.keepClipTimes(times), !written.isEmpty else { return }
            written.forEach(replaceDay(with:))
            let kept = written.flatMap(\.clips).filter { times[$0.id] != nil && !$0.hasTimeCutOff }
            // Undo of an edit made before this puts the cut-off time back: it is read again then.
            clipTimesAttempted.subtract(kept.map(\.id))
            ClipLineUps.shared.timesReadAgain(ofSessions: Set(kept.compactMap(\.sessionID)))
        }
    }
}
