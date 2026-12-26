import Foundation
import ProjectModel

/// One step of the Logbook's Undo that reaches several sessions (#934): what it changed in the track library, and
/// the sessions as they are read. It is registered before they are, so Undo half-way has something to take back.
@MainActor final class CircuitTimingStep {
    let name: String
    /// What it is called where it was taken back from the bar, and Edit ▸ Undo puts it forward again.
    let backName: String
    /// `nil` for sessions only brought up to their circuit.
    let kept: KeptLine?
    /// The sessions it is to read, but for the one the line was placed on.
    var due: [UUID]
    var waiting: [UUID] = []
    var sessions = RetimedSessions()
    /// Read after the step was taken back, and to be put back too.
    var late = RetimedSessions()
    var isTakenBack = false
    /// The line it moved was moved again while its sessions were being read.
    var isOvertaken = false
    var activity: CircuitTimingActivity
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

    init(name: String, backName: String, kept: KeptLine?, due: [UUID], activity: CircuitTimingActivity) {
        (self.name, self.backName, self.kept, self.due, self.activity) = (name, backName, kept, due, activity)
    }

    /// Has it not read those of `ids` that wait for it.
    func drop(_ ids: Set<UUID>) {
        let dropped = waiting.filter(ids.contains)
        due.removeAll(where: dropped.contains)
        waiting.removeAll(where: dropped.contains)
        activity.total -= dropped.count
    }
}

/// What a move changed in the track library: the line, and the turns pinned with it.
struct KeptLine {
    let move: CircuitLineMove
    /// The definitions it changed as they were.
    private let earlier: [String: TrackDefinition]

    init(_ move: CircuitLineMove, in tracks: TrackLibrary) {
        self.move = move
        earlier = Dictionary(
            move.keys.compactMap { key in tracks.definition(id: key).map { (key, $0) } },
            uniquingKeysWith: { first, _ in first })
    }

    private var lineBefore: LapLineSpec? { earlier[move.key]?.startFinish }

    /// Whether the circuit has the line it was moved to, and no other since.
    func isThere(in tracks: TrackLibrary) -> Bool {
        tracks.definition(id: move.key)?.startFinish?.isSameLine(as: move.line) == true
    }

    /// Moves the line and pins the turns, all or nothing.
    func make(in tracks: TrackLibrary) throws {
        try tracks.whole(move.keys) {
            // Before the line, so that nothing counts them from it meanwhile.
            for pins in move.pinned { try tracks.pinTurns(pins.turns, id: pins.key) { pins.fresh } }
            try tracks.setTiming(line: move.line.forCircuit(inPlaceOf: lineBefore), id: move.key) { move.fresh }
            // With no definition and none to begin, nothing was written: the others would be read for a line not there.
            guard isThere(in: tracks) else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    /// Whether the circuit has the line it was moved from, and none placed since.
    func canBeMadeAgain(in tracks: TrackLibrary) -> Bool {
        guard let now = tracks.definition(id: move.key)?.startFinish else { return lineBefore == nil }
        return lineBefore.map(now.isSameLine) == true
    }

    /// Puts the line and the turns back, all or nothing. A line placed since stays, and so do turns named since.
    func takeBack(in tracks: TrackLibrary) throws {
        guard isThere(in: tracks) else { return }
        try tracks.whole(move.keys) {
            try tracks.restoreTiming(of: earlier[move.key], id: move.key)
            for pins in move.pinned where tracks.definition(id: pins.key)?.turnNames == pins.turns {
                try tracks.restoreTurns(of: earlier[pins.key], id: pins.key)
            }
        }
    }
}

// MARK: - Undo

extension CircuitRetimer {
    /// `name` says what the step in the Edit menu does, there where it is taken back and then put forward again.
    func register(_ step: CircuitTimingStep, _ undo: UndoManager?, name: String) {
        guard let undo else { return }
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
        step.undo?.removeAllActions(withTarget: step)
    }

    /// **Undo** in the bar: takes back what the bar is about, whatever was done since, and Edit ▸ Undo puts it forward
    /// again. Not over a line placed since, which is said.
    public func undoShown() {
        guard let step = onShow, !step.isTakenBack else { return }
        guard step.kept?.isThere(in: tracks()) != false else {
            withdraw { $0 === step }
            return say(
                step, "The circuit's line has been placed elsewhere since, so this can no longer be undone here.")
        }
        if takeBack(step) == .done { registerAnew(step, name: step.backName) }
    }

    /// **Try Again** in the bar, for what could not be written.
    public func tryAgain() { onShow?.trouble?.again?() }

    /// The line where it was, the turns called what they were, and the laps from before, from memory. A session that
    /// is being read is put back when it is done (`take`).
    private func takeBack(_ step: CircuitTimingStep) -> CircuitTimingStep.Outcome {
        let named = besides(step)
        guard change(step.sessions, { try step.kept?.takeBack(in: tracks()) }) else {
            say(step, "The Logbook or the circuit's line could not be written, so nothing was undone.") {
                [weak self] in
                guard let self, takeBack(step) == .done else { return }
                registerAnew(step, name: step.backName)
            }
            return .failed
        }
        step.isTakenBack = true
        step.waiting = []
        nameTurns(of: named)
        settle(step)
        withdraw { $0 === step }
        show()
        return .done
    }

    /// Redo: the line where it was moved to, the laps it gave, and the rest read.
    private func putForward(_ step: CircuitTimingStep) -> CircuitTimingStep.Outcome {
        guard step.kept?.canBeMadeAgain(in: tracks()) != false else {
            say(step, "The circuit's line has been placed elsewhere since, so nothing was redone.")
            return .gone
        }
        // Laps by a line that is the circuit's no more are not put forward: those sessions are read again.
        let current = step.sessions.leaving(out: outdated(step))
        guard change(current.reversed, { try step.kept?.make(in: tracks()) }) else {
            say(step, "The Logbook or the circuit's line could not be written, so nothing was redone.") {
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
        // What could not be put back has what is put forward already.
        step.sessions.add(step.late)
        step.late = RetimedSessions()
        (step.isTakenBack, step.isOvertaken) = (false, false)
        nameTurns(of: besides(step))
        settle(step)
        begin(step)
        return .done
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
        guard change(step.late, {}) else { return sayLate(step) }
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
    func change(_ sessions: RetimedSessions, _ library: () throws -> Void) -> Bool {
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
        let keys = Set(step.kept?.move.pinned.map(\.key) ?? [])
        guard !keys.isEmpty else { return [] }
        let read = Set(step.due).union(step.sessions.ids)
        return logbook().entries()
            .filter { keys.contains(LogbookFilter.circuitKey(of: $0)) && !read.contains($0.id) }.map(\.id)
    }
}
