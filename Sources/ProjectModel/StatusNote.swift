import Foundation

/// The changes of a project registered with Undo, in order, as far as Undo and Redo have gone
/// through them (#894): what tells whether the step a status sentence spoke of is still in place.
///
/// Each change the document registers is one action here, as it is one action of the undo
/// manager: a step of several changes is several actions, and its Undo takes back as many. A new
/// change forgets what was undone, as the undo manager forgets its Redo.
public struct UndoLedger: Sendable, Equatable {
    /// How a change came to be registered.
    public enum Change: Sendable { case new, undo, redo }

    private var done: [Int] = []
    private var undone: [Int] = []
    private var next = 0

    public init() {}

    public mutating func record(_ change: Change) {
        switch change {
        case .new:
            done.append(next)
            next += 1
            undone.removeAll()
        case .undo:
            if let last = done.popLast() { undone.append(last) }
        case .redo:
            if let last = undone.popLast() { done.append(last) }
        }
    }

    /// The latest action in place: the step a sentence said now speaks of. `nil` before any.
    public var latest: Int? { done.last }

    /// Whether `action` is in place: not taken back, or taken back and redone.
    public func holds(_ action: Int?) -> Bool { action.map(done.contains) ?? true }
}

/// A sentence the status line says about a step the app took for the user — a file lined up, a gap
/// left between recordings, a video cropped to fill the frame — tied to that step (#894).
///
/// The review undid both steps of adding a data file and the line still said the file was lined up.
/// Clearing the line on every Undo would lose what it says about something else: a file refused,
/// the doubt about whose data a file is, which the driver still needs after taking back a nudge of a
/// gauge. So the sentence goes only when Undo takes back the step it spoke of, however many later
/// steps are undone first, and comes back with the Redo of that step. Anything else the line says
/// stays, and words the driver closed, or that another message replaced, never come back.
///
/// A step the app folds into the one that added the file (`FileAddition`) has no action of its
/// own: its sentence is tied to the addition's, and goes with that.
public struct StatusNote: Equatable, Sendable {
    /// What the status line says.
    public let words: String
    /// The ledger's latest action when it was said.
    public let action: Int?

    /// The part of `words` that is not of the step, which its Undo leaves on the line (#1089).
    private var staying: String?

    public init(_ words: String, after action: Int?) {
        self.words = words
        self.action = action
    }

    /// The note, said after `sentence`, which is of no step.
    public func following(_ sentence: String) -> StatusNote {
        var note = StatusNote(sentence + " " + words, after: action)
        note.staying = sentence
        return note
    }

    /// Whether this note's own Undo took its words off the line, so the Redo of its step puts
    /// them back. Words the driver closed, or that another message replaced, stay gone.
    public private(set) var clearedByUndo = false

    /// What the status line says once an Undo or a Redo has left `ledger` as it is, while it was
    /// saying `current`.
    public mutating func status(afterUndo isUndo: Bool, in ledger: UndoLedger, showing current: String?) -> String? {
        let inPlace = ledger.holds(action)
        if isUndo {
            guard current == words, !inPlace else { return current }
            clearedByUndo = true
            return staying
        }
        guard clearedByUndo, current == staying, inPlace else { return current }
        clearedByUndo = false
        return words
    }
}
