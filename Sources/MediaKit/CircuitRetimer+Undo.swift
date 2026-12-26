import Foundation
import ProjectModel

/// One step of the Logbook's Undo that reaches several sessions (#934): what it changed in the track library, and
/// the sessions as they are read. It is registered before they are, so Undo half-way has something to take back.
@MainActor final class CircuitTimingStep {
    /// What the move changed in the track library; `nil` for sessions only brought up to it.
    struct Kept {
        var move: CircuitLineMove
        var earlier: TrackDefinition?
    }

    let name: String
    let kept: Kept?
    /// The sessions it is to read, but for the one the line was placed on.
    var due: [UUID]
    var waiting: [UUID] = []
    var sessions = RetimedSessions()
    var isTakenBack = false
    var activity: CircuitTimingActivity
    /// The sessions that stay as they were, by why.
    var unread: [UUID: Unread] = [:] {
        didSet {
            activity.missing = unread.values.count { $0 == .missing }
            activity.withoutLaps = unread.values.count { $0 == .withoutLaps }
            activity.notWritten = unread.values.count { $0 == .notWritten }
        }
    }
    /// Told when nothing more is read for it.
    var ended: [CheckedContinuation<Void, Never>] = []
    weak var undo: UndoManager?

    enum Unread {
        case missing
        case withoutLaps
        case notWritten
    }

    init(name: String, kept: Kept?, due: [UUID], activity: CircuitTimingActivity) {
        (self.name, self.kept, self.due, self.activity) = (name, kept, due, activity)
    }

    /// The circuit, whatever the configuration; `nil` for sessions of any.
    var circuitID: String? { kept.map { CircuitKey.base(of: $0.move.key) } }
}

// MARK: - Undo

extension CircuitRetimer {
    func register(_ step: CircuitTimingStep, _ undo: UndoManager?) {
        guard let undo else { return }
        step.undo = undo
        // An undo manager does not keep its target: nothing but this has the step once it is read.
        undo.registerUndo(withTarget: step) { [weak self, step] _ in
            MainActor.assumeIsolated {
                if step.isTakenBack { self?.putForward(step) } else { self?.takeBack(step) }
                // Registered while undoing, so it is Redo's.
                self?.register(step, undo)
            }
        }
        undo.setActionName(step.name)
    }

    /// **Undo** in the bar: takes back what the bar is about, whatever was done since. That is then an edit like
    /// any other, and Edit ▸ Undo puts it forward again.
    public func undoShown() {
        guard let step = steps.first ?? shown, !step.isTakenBack else { return }
        let undo = step.undo
        undo?.removeAllActions(withTarget: step)
        takeBack(step)
        register(step, undo)
    }

    /// The line where it was, the turns called what they were, and the laps from before, from memory. A session that
    /// is being read is put back when it is done (`take`).
    private func takeBack(_ step: CircuitTimingStep) {
        step.isTakenBack = true
        step.waiting = []
        if let kept = step.kept {
            // Named since, they are the driver's.
            let now = tracks().definition(id: kept.move.key)?.turnNames
            let withTurns = kept.move.turns != nil && now == kept.move.turns
            try? tracks().restoreTiming(of: kept.earlier, withTurns: withTurns, id: kept.move.key)
            if withTurns { turnsChanged(besides(step)) }
        }
        putBack(step.sessions)
        if shown === step { shown = nil }
        show()
    }

    /// Redo: the line where it was moved to, the laps it gave, and the rest read.
    private func putForward(_ step: CircuitTimingStep) {
        step.isTakenBack = false
        if let kept = step.kept {
            try? keep(kept.move, over: kept.earlier)
            if kept.move.turns != nil { turnsChanged(besides(step)) }
        }
        putBack(step.sessions.reversed)
        begin(step)
    }

    func putBack(_ sessions: RetimedSessions) {
        let logbook = logbook()
        for id in sessions.ids {
            guard let now = logbook.entry(id: id), let back = sessions.takingBack(now) else { continue }
            try? logbook.save(back, keepingModified: true)
        }
        wrote(sessions.ids)
    }
}
