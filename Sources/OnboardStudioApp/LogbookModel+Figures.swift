import Foundation
import MediaKit
import ProjectModel

// MARK: - Figures read again (#753)

extension LogbookModel {
    /// Reads the sector times and speeds (#557), the GPS quality (#555), the grip (#558) and the
    /// top speed and distance read around untrustworthy GPS (#753) of a session entered before
    /// they were kept, once, off the main thread, and writes them with no step of Undo: they are
    /// the file's, not an edit, and Undo of an edit made before puts back laps that are
    /// read again when next shown. A session whose file cannot be found is left as it was.
    func readSplits(of entry: LogbookEntry) async {
        guard entry.needsAReading, let session = await session(for: entry),
            var latest = AppLogbook.shared.entry(id: entry.id), latest.needsAReading
        else { return }
        if latest.needsSplitReading { latest.readSplits(of: session) }
        if latest.needsGPSReading { latest.readGPS(of: session) }
        if latest.needsFigureReading { latest.readFigures(of: session) }
        if latest.needsGripReading {
            // Every lap's profile and the corners: off the main actor.
            latest.grip = await Task.detached(priority: .utility) { GripRecord(session: session) }.value
            latest.gripMeasurement = LogbookEntry.gripMeasurement
        }
        try? AppLogbook.shared.save(latest)
        replaceEntry(with: latest)
    }

    /// After every reload: the sessions whose top speed, distance and lap speeds were read before
    /// they left out the stretches their GPS cannot be trusted in, and those whose grip was learned
    /// before each lap's G was checked against the GPS (#828), read again from their files off the
    /// main thread, so the Season's total and the car's grip limit come right without each session
    /// being opened. Bookkeeping, not an edit: no step of Undo. Each is tried once a run; one whose
    /// file cannot be read keeps what it has, and is tried again at the next launch.
    ///
    /// The same for a session whose Grip row names its corners by other turns than its circuit's
    /// now (#907) — read without them, or before Name Turns… changed them — so the sentence uses
    /// the circuit's turns and names. Each is tried once a run for each set of turns: naming them
    /// again tries it again.
    func readFiguresAgain() {
        let tracks = TrackLibrary.app
        let renamed = LogbookReferences.gripNamingOtherTurns(in: entries, tracks: tracks)
            .filter { id, turns in turnsAttempted[id] != turns }
        let stale = entries.filter { $0.needsReadingAgain && !figuresAttempted.contains($0.id) }.map(\.id)
        let due = Array(Set(stale).union(renamed.keys))
        guard !due.isEmpty else { return }
        figuresAttempted.formUnion(due)
        turnsAttempted.merge(renamed) { _, new in new }
        let logbook = AppLogbook.shared
        Task { @MainActor in
            let unread = await Task.detached(priority: .utility) {
                LogbookReferences.readFiguresAgain(of: due, in: logbook, tracks: tracks)
            }
            .value
            if unread.count < due.count { reload() }
        }
    }

    /// A track definition was saved or removed (#907): a circuit's turns may have been named or
    /// moved, so the plans are read again and so is the grip of each session whose Grip row named
    /// its corners by the turns as they were.
    func trackDefinitionsChanged() {
        guard hasLoaded else { return }
        reloadPlans()
        readFiguresAgain()
    }
}
