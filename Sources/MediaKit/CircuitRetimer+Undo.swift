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
    /// What could not be written, and how to try that again.
    var trouble: Trouble? { didSet { activity.trouble = trouble?.words } }
    weak var undo: UndoManager?

    struct Trouble {
        var words: String
        var again: () -> Void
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

    /// Redo. A line placed since it was taken back stays.
    func makeAgain(in tracks: TrackLibrary) throws {
        let now = tracks.definition(id: move.key)?.startFinish
        guard now == lineBefore || now.flatMap({ line in lineBefore.map(line.isSameLine) }) == true else { return }
        try make(in: tracks)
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
                // One that could not be written is tried again from the bar.
                guard let self, step.isTakenBack ? self.putForward(step) : self.takeBack(step) else { return }
                // Registered while undoing, so it is Redo's.
                self.register(step, step.undo, name: name)
            }
        }
        undo.setActionName(name)
    }

    /// **Undo** in the bar: takes back what the bar is about, whatever was done since. That is then an edit like
    /// any other, and Edit ▸ Undo puts it forward again. Not over a line placed since.
    public func undoShown() {
        guard let step = onShow, !step.isTakenBack, step.kept?.isThere(in: tracks()) != false else { return dismiss() }
        step.undo?.removeAllActions(withTarget: step)
        if takeBack(step) { register(step, step.undo, name: step.backName) }
    }

    /// **Try Again** in the bar, for what could not be written.
    public func tryAgain() { onShow?.trouble?.again() }

    /// The line where it was, the turns called what they were, and the laps from before, from memory. A session that
    /// is being read is put back when it is done (`take`). `false` when that could not be written, and nothing was.
    private func takeBack(_ step: CircuitTimingStep) -> Bool {
        let named = besides(step)
        guard change(step.sessions, { try step.kept?.takeBack(in: tracks()) }) else {
            fail(step, "The Logbook or the circuit's line could not be written, so nothing was undone.") {
                [weak self] in
                guard let self, takeBack(step) else { return }
                register(step, step.undo, name: step.backName)
            }
            return false
        }
        step.isTakenBack = true
        step.waiting = []
        step.trouble = nil
        nameTurns(of: named)
        if shown === step { shown = nil }
        show()
        return true
    }

    /// Redo: the line where it was moved to, the laps it gave, and the rest read.
    private func putForward(_ step: CircuitTimingStep) -> Bool {
        guard change(step.sessions.reversed, { try step.kept?.makeAgain(in: tracks()) }) else {
            fail(step, "The Logbook or the circuit's line could not be written, so nothing was redone.") {
                [weak self] in
                guard let self, putForward(step) else { return }
                register(step, step.undo, name: step.name)
            }
            return false
        }
        (step.isTakenBack, step.isOvertaken) = (false, false)
        step.trouble = nil
        nameTurns(of: besides(step))
        begin(step)
        return true
    }

    /// A session that was being read when its step was taken back.
    func takeBackLate(_ step: CircuitTimingStep) {
        guard change(step.late, {}) else {
            return fail(step, "The Logbook could not be written, so a session kept laps that were undone.") {
                [weak self] in self?.takeBackLate(step)
            }
        }
        step.late = RetimedSessions()
        step.trouble = nil
        if shown === step { shown = nil }
        show()
    }

    private func fail(_ step: CircuitTimingStep, _ words: String, again: @escaping () -> Void) {
        step.trouble = .init(words: words, again: again)
        shown = step
        show()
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
