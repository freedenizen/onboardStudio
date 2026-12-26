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
        guard entry.needsAReading, let held = await session(for: entry) else { return }
        let written = await figureWriter.write(entry.id, keepingModified: false) { entry, mappings, tracks in
            LogbookReferences.readWhatIsMissing(of: &entry, held: held, through: mappings, tracks: tracks)
        }
        if let entry = written.entry { replaceEntry(with: entry) }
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
    ///
    /// And the figures and the corners not read because no line timed the session's laps (#981), once it has
    /// another.
    func readFiguresAgain() {
        let tracks = TrackLibrary.app
        let corners = takeChanged(&cornerLines)
        if !corners.isEmpty { Task { await readCorners(of: Array(corners)) } }
        for id in takeChanged(&figureLines) {
            figuresAttempted.remove(id)
            turnsAttempted[id] = nil
        }
        let renamed = LogbookReferences.gripNamingOtherTurns(in: entries, tracks: tracks)
            .filter { id, turns in turnsAttempted[id] != turns }
        // One waiting to be read for its mapping (#931) comes right with it: not read twice.
        let waiting = LogbookReferences.dueForMapping(in: entries, through: mappings, tracks: tracks)
        let stale = entries.filter { $0.needsReadingAgain && !figuresAttempted.contains($0.id) }.map(\.id)
        let due = Set(stale).union(renamed.keys).filter { waiting[$0] == nil }
        guard !due.isEmpty else { return }
        figuresAttempted.formUnion(due)
        turnsAttempted.merge(renamed.filter { due.contains($0.key) }) { _, new in new }
        Task { @MainActor in
            var wasRead = false
            for id in due {
                let written = await figureWriter.write(id, keepingModified: false) { entry, mappings, tracks in
                    LogbookReferences.readFiguresAgain(of: &entry, through: mappings, tracks: tracks)
                }
                if written.outcome == .read { wasRead = true }
                // Still due, whether or not anything was read: its laps were not there to read them from.
                let isStillDue = await Task.detached(priority: .utility) {
                    written.entry.map { LogbookReferences.figuresAreDue(of: $0, in: tracks) } ?? false
                }.value
                figureLines.note(isStillDue ? written.lines : nil, for: id)
            }
            if wasRead {
                reload()
            } else if !figureLines.sessions.isDisjoint(with: due) {
                // A line saved since one was read has been heard of already, before it was noted.
                readFiguresAgain()
            }
        }
    }

    /// A track definition was saved or removed (#907): a circuit's turns may have been named or
    /// moved, so the plans are read again and so is the grip of each session whose Grip row named
    /// its corners by the turns as they were.
    func trackDefinitionsChanged() {
        guard hasLoaded else { return dropReadings() }
        reloadPlans()
        // What could not be brought up to a circuit's line as it was may be by the one there is now (#934).
        circuitRetimer.definitionsChanged()
        // A line put back may find the laps whose figures were left behind (#931).
        readForMappings()
        readFiguresAgain()
        // Or the laps some edges could not be measured from (#981).
        if !edgesWithoutLaps.isEmpty { measureNewEdges() }
    }
}
