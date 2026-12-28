import Foundation
import ProjectModel
import TelemetryKit

/// One step of the Logbook's Undo that reaches several sessions (#934): what it changed in the track library, and
/// the sessions as they are read. It is registered before they are, so Undo half-way has something to take back.
@MainActor final class CircuitTimingStep {
    let name: String
    /// What it is called where it was taken back from the bar, and Edit ▸ Undo puts it forward again.
    let backName: String
    /// `nil` for sessions only brought up to their circuit.
    var kept: KeptCircuit?
    /// The sessions it is to read, with the one of the sheet, which is read before the others.
    var due: [UUID]
    var waiting: [UUID] = []
    var sessions = RetimedSessions()
    /// Read after the step was taken back, and to be put back too.
    var late = RetimedSessions()
    var isTakenBack = false
    /// What it changed was changed again while its sessions were being read.
    var isOvertaken = false
    var activity: CircuitTimingActivity
    /// What its sessions are read for, and what the bar calls that when all of its change is made.
    var work: CircuitTimingActivity.Work
    let wording: CircuitTimingActivity.Work
    /// The parts of its change that were made the last time, none where that failed, and those it took back.
    var made: KeptCircuit.Parts
    var takenBack: KeptCircuit.Parts = []
    /// The sessions that stay as they were, by why.
    var unread: [UUID: Unread] = [:] {
        didSet {
            activity.missing = unread.values.count { $0 == .missing }
            activity.withoutLaps = unread.values.count { $0 == .withoutLaps }
            activity.notWritten = unread.values.count { $0 == .notWritten }
        }
    }
    /// The bar has said what came of it.
    var isSaid = false
    /// What could not be done, and how to try that again, where that can help.
    var trouble: Trouble? {
        didSet { (activity.trouble, activity.canTryAgain) = (trouble?.words, trouble?.again != nil) }
    }
    weak var undo: UndoManager?
    /// It is on its way back to its place in the Edit menu (`keepPlace`).
    var isOutOfPlace = false

    struct Trouble {
        var words: String
        var again: (() -> Void)?
    }

    /// What came of taking a step back or putting it forward again.
    enum Outcome {
        case done
        /// Nothing could be written, and the step is as it was.
        case failed
        /// There is nothing left to do it with.
        case gone
    }

    enum Unread {
        case missing
        case withoutLaps
        case notWritten
    }

    init(name: String, backName: String, kept: KeptCircuit?, due: [UUID], activity: CircuitTimingActivity) {
        (self.name, self.backName, self.kept, self.due, self.activity) = (name, backName, kept, due, activity)
        (work, wording, made) = (activity.work, activity.work, kept?.change.parts ?? [])
    }

    /// What it changed of the circuit, for what could not be written.
    var keptWords: String { kept?.change.what ?? "line" }

    /// Has it not read those of `ids` that wait for it.
    func drop(_ ids: Set<UUID>) {
        let dropped = waiting.filter(ids.contains)
        due.removeAll(where: dropped.contains)
        waiting.removeAll(where: dropped.contains)
        activity.total -= dropped.count
    }
}

// MARK: - Undo

extension CircuitRetimer {
    /// `name` says what the step in the Edit menu does, there where it is taken back and then put forward again.
    func register(_ step: CircuitTimingStep, _ undo: UndoManager?, name: String) {
        guard let undo else {
            if step.activity.origin != nil { waitingForUndo.append(step) }
            return
        }
        step.undo = undo
        // An undo manager does not keep its target: nothing but this has the step once it is read.
        undo.registerUndo(withTarget: step) { [weak self, step] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch step.isTakenBack ? self.putForward(step) : self.takeBack(step) {
                // Registered while undoing, so it is Redo's.
                case .done: self.register(step, step.undo, name: name)
                case .failed: self.keepPlace(step, name: name)
                case .gone: self.forget(step)
                }
            }
        }
        undo.setActionName(name)
    }

    /// The Logbook has a window: the steps made without one are in its Edit menu now, each a step of its own.
    public func giveUndo(to undo: UndoManager) {
        let steps = waitingForUndo
        waitingForUndo = []
        // One pass of the run loop is one step otherwise.
        let groupsByEvent = undo.groupsByEvent
        if undo.groupingLevel == 0 { undo.groupsByEvent = false }
        defer { undo.groupsByEvent = groupsByEvent }
        for step in steps {
            undo.beginUndoGrouping()
            register(step, undo, name: step.isTakenBack ? step.backName : step.name)
            undo.endUndoGrouping()
        }
    }

    /// Leaves a step that could not be undone, or redone, where it is in the Edit menu. An undo manager has let go of
    /// it by now, and what it is told meanwhile goes to the other of Undo and Redo: there the step waits until this is
    /// over, and going back over that puts it where it was, with what is before and after it untouched.
    private func keepPlace(_ step: CircuitTimingStep, name: String) {
        guard let undo = step.undo else { return }
        let isUndoing = undo.isUndoing
        step.isOutOfPlace = true
        undo.registerUndo(withTarget: step) { [weak self, step] _ in
            MainActor.assumeIsolated {
                step.isOutOfPlace = false
                self?.register(step, step.undo, name: name)
            }
        }
        undo.setActionName(name)
        Task {
            // Tried again and done already, or something else was done since.
            guard step.isOutOfPlace, (isUndoing ? undo.redoActionName : undo.undoActionName) == name else { return }
            if isUndoing { undo.redo() } else { undo.undo() }
        }
    }

    /// Takes a step with nothing left to do out of the menu. What an undo manager is told nothing in the place of stays
    /// there as an empty one, called what the step was; one with something to remove goes with it.
    private func forget(_ step: CircuitTimingStep) {
        guard let undo = step.undo else { return }
        undo.registerUndo(withTarget: step) { _ in }
        Task { undo.removeAllActions(withTarget: step) }
    }

    /// Done from the bar, whatever was done since: that is an edit like any other, in place of the one in the menu.
    private func registerAnew(_ step: CircuitTimingStep, name: String) {
        withdrawFromMenu(step)
        register(step, step.undo, name: name)
    }

    /// Takes a step out of the Edit menu while nothing is being undone or redone, wherever it is in it.
    private func withdrawFromMenu(_ step: CircuitTimingStep) {
        step.isOutOfPlace = false
        waitingForUndo.removeAll { $0 === step }
        step.undo?.removeAllActions(withTarget: step)
    }

    /// **Undo** in the bar: takes back what the bar is about, whatever was done since, and Edit ▸ Undo puts it forward
    /// again. Not over a line placed since, which is said.
    public func undoShown() {
        guard let step = onShow, !step.isTakenBack, step.activity.canUndo else { return }
        if let kept = step.kept, step.partsThere(in: tracks()).isEmpty {
            withdraw { $0 === step }
            return say(step, "\(KeptCircuit.changedSince(kept.change.parts)), so this can no longer be undone here.")
        }
        if takeBack(step) == .done { registerAnew(step, name: step.backName) }
    }

    /// **Try Again** in the bar, for what could not be written.
    public func tryAgain() { onShow?.trouble?.again?() }

    /// The line and the sectors where they were, the turns called what they were, and the laps from before, from memory.
    /// A session that is being read is put back when it is done (`take`).
    private func takeBack(_ step: CircuitTimingStep) -> CircuitTimingStep.Outcome {
        let named = besides(step)
        let split = Split(before: step, applying: step.sessions, in: self)
        let parts = step.partsThere(in: tracks())
        guard write(step.sessions, { try step.kept?.takeBack(parts, in: tracks()) }) else {
            say(step, "The Logbook or the circuit's \(step.keptWords) could not be written, so nothing was undone.") {
                [weak self] in
                guard let self, takeBack(step) == .done else { return }
                registerAnew(step, name: step.backName)
            }
            return .failed
        }
        // A step that could not change the circuit does all of it with Redo.
        (step.isTakenBack, step.takenBack) = (true, step.made.isEmpty ? step.kept?.change.parts ?? [] : parts)
        step.waiting = []
        nameTurns(of: named)
        settle(step)
        withdraw { $0 === step }
        show()
        splitAgain(split)
        return .done
    }

    /// Redo: the line where it was moved to, the laps it gave, and the rest read. Of a step of both, one that was changed
    /// since is not made again, and the bar says so.
    private func putForward(_ step: CircuitTimingStep) -> CircuitTimingStep.Outcome {
        let parts = step.partsToMakeAgain(in: tracks())
        if let kept = step.kept, parts.isEmpty {
            say(step, KeptCircuit.words(notRedone: kept.change.parts, redone: []))
            return .gone
        }
        // The laps by its line went back even where the line did not, and are not put forward without it.
        let changed = step.takenBack.union(step.made.intersection(.line)).subtracting(parts)
        // Laps by a line that is the circuit's no more are not put forward: those sessions are read again.
        let current =
            step.kept == nil ? step.sessions.leaving(out: outdated(step)) : step.sessions(toPutForwardWith: parts)
        let split = Split(before: step, applying: current.reversed, in: self)
        guard write(current.reversed, { try step.kept?.make(parts, in: tracks()) }) else {
            say(step, "The Logbook or the circuit's \(step.keptWords) could not be written, so nothing was redone.") {
                [weak self] in
                guard let self else { return }
                switch putForward(step) {
                case .done: registerAnew(step, name: step.name)
                case .failed: break
                case .gone: withdrawFromMenu(step)
                }
            }
            return .failed
        }
        step.sessions = current
        step.isMade(parts)
        // What could not be put back has what is put forward already.
        step.sessions.add(step.late)
        step.late = RetimedSessions()
        (step.isTakenBack, step.isOvertaken) = (false, false)
        nameTurns(of: besides(step))
        settle(step)
        begin(step)
        // Laps from memory have the sectors the step gave them, which may not be the circuit's now.
        splitAgain(split, besides: step.kept?.change.sectors == nil ? [] : current.ids)
        if !changed.isEmpty { say(step, KeptCircuit.words(notRedone: changed, redone: parts)) }
        return .done
    }

    /// The sectors of the sessions a step reaches, as they are before it is taken back or put forward again.
    private struct Split {
        let key: String?
        /// The circuit's.
        let sectors: SectorSpec?
        /// Sessions split another way since the step wrote them.
        let since: Set<UUID>

        @MainActor init(before step: CircuitTimingStep, applying sessions: RetimedSessions, in retimer: CircuitRetimer)
        {
            key = step.kept?.change.key
            sectors = key.map { retimer.tracks().definition(id: $0)?.sectors.cut ?? SectorSpec() }
            let logbook = retimer.logbook()
            since = sessions.ids.filter { id in
                logbook.entry(id: id).map { $0.lapTiming?.sectors != sessions.made(id)?.lapTiming?.sectors } ?? false
            }
        }
    }

    /// Reads the sectors again of sessions that a step taken back, or put forward again, left split otherwise than their
    /// circuit is: those split another way since the step wrote them, whose laps went back with sectors from before that;
    /// and where the step's sectors went back, those split into them that it did not split itself. Not one that was
    /// behind its circuit before the step: that is offered. `written` are those a step of the sectors has just put
    /// forward. With no step of Undo, as it follows from one.
    private func splitAgain(_ split: Split, besides written: Set<UUID> = []) {
        guard let key = split.key, let before = split.sectors else { return }
        let definition = tracks().definition(id: key)
        let now = definition?.sectors.cut ?? SectorSpec()
        let due = logbook().entries().filter { entry in
            // The gates of its file are what it is to have, while the circuit has none chosen.
            guard LogbookFilter.circuitKey(of: entry) == key, !entry.isRuns, entry.completeLapCount > 0,
                !pending.contains(entry.id), let its = entry.lapTiming?.sectors,
                its != entry.sectorsToHave(from: definition)
            else { return false }
            return split.since.contains(entry.id) || written.contains(entry.id) || (before != now && its == before)
        }
        guard !due.isEmpty else { return }
        var activity = CircuitTimingActivity(.sectors, title: "", total: due.count)
        activity.canUndo = false
        begin(CircuitTimingStep(name: "", backName: "", kept: nil, due: due.map(\.id), activity: activity))
    }

    /// The sessions `step` only brought up to their circuit and that it left with a line, or sectors, that are not the
    /// circuit's now.
    private func outdated(_ step: CircuitTimingStep) -> Set<UUID> {
        guard step.kept == nil else { return [] }
        let tracks = tracks()
        return Set(
            step.due.filter { id in
                guard let made = step.sessions.made(id) else { return false }
                guard step.activity.work == .line else {
                    return made.lapTiming?.sectors != LogbookReferences.circuitSectors(for: made, in: tracks)
                }
                guard let line = made.lapTiming?.line ?? made.circuitLineTried else { return false }
                return LogbookReferences.circuitLine(for: made, in: tracks)?.line.isSameLine(as: line) != true
            })
    }

    /// A session that was being read when its step was taken back.
    func takeBackLate(_ step: CircuitTimingStep) {
        guard write(step.late, {}) else { return sayLate(step) }
        step.late = RetimedSessions()
        settle(step)
        show()
    }

    /// The line is back where it was, and only laps are left to put back: tried again, no line is written.
    func sayLate(_ step: CircuitTimingStep) {
        say(step, "The Logbook could not be written, so a session kept laps that were undone.") { [weak self] in
            self?.takeBackLate(step)
        }
    }

    /// Says over everything else what could not be done of `step`, until it is, or is dismissed.
    private func say(_ step: CircuitTimingStep, _ words: String, again: (() -> Void)? = nil) {
        settle(step)
        step.trouble = .init(words: words, again: again)
        troubled.append(step)
        show()
    }

    func settle(_ step: CircuitTimingStep) {
        step.trouble = nil
        troubled.removeAll { $0 === step }
    }

    /// Takes `sessions` back in the Logbook and makes the change of the track library that goes with it; neither
    /// where one cannot be written, or the laps would be by another line than the circuit's with nothing said.
    func write(_ sessions: RetimedSessions, _ library: () throws -> Void) -> Bool {
        let logbook = logbook()
        var before: [LogbookEntry] = []
        do {
            for id in sessions.ids {
                guard let now = logbook.entry(id: id), let back = sessions.takingBack(now) else { continue }
                try logbook.save(back, keepingModified: true)
                before.append(now)
            }
            try library()
        } catch {
            for entry in before { try? logbook.save(entry, keepingModified: true) }
            return false
        }
        if !sessions.isEmpty { wrote(sessions.ids) }
        return true
    }

    func nameTurns(of sessions: [UUID]) { if !sessions.isEmpty { turnsChanged(sessions) } }

    /// The sessions whose turns `step` pinned and that it does not time again: their corners have other names.
    func besides(_ step: CircuitTimingStep) -> [UUID] {
        guard let change = step.kept?.change else { return [] }
        let keys = Set(change.pinned.map(\.key) + (change.changesTurns ? [change.key] : []))
        guard !keys.isEmpty else { return [] }
        let read = Set(step.due).union(step.sessions.ids)
        return logbook().entries()
            .filter { keys.contains(LogbookFilter.circuitKey(of: $0)) && !read.contains($0.id) }.map(\.id)
    }
}
