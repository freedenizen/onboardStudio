import Foundation
import ProjectModel

// MARK: - Adding files is one step of Undo (#867)

extension EditorModel {
    /// Where the document stands: its count of steps of Undo and of saves.
    var documentMark: FileAddition.Mark { FileAddition.Mark(step: document.undoSteps, saves: document.saves) }

    /// Runs `body`, an action of the user's that adds files to the project, as one addition: what
    /// the app then does to the files by itself, once they have loaded, is part of its step of
    /// Undo (`FileAddition`). Actions nest; the outermost one stamps the addition.
    func addingFiles(_ body: () -> Void) {
        addition.begin(at: documentMark)
        body()
        addition.end(at: documentMark, name: document.lastStepName)
    }

    /// Whether a data file of the last addition still waits for what follows its first reading —
    /// its sync, its circuit, its details, its entry in the logbook. One that cannot be read waits
    /// for nothing.
    var addedDataIsPending: Bool {
        let pending =
            [pendingAutoSync, pendingTrackLookup, pendingDetails].compactMap(\.self) + pendingLogbook.map(\.id)
        return pending.contains { addition.inputs.contains($0) && project.input($0) != nil && problems[$0] == nil }
    }

    /// The action under way added `id`.
    func noteAdded(_ id: InputID, isData: Bool) { addition.added(id, isData: isData) }

    /// Runs `body` — what the app does by itself to `ids`, files just added — as part of the step
    /// that added them while that step is still the latest (#867): its edits are folded into it,
    /// with no step of their own. Otherwise they are steps of their own, named as they always were.
    ///
    /// The latest by the document's count, and by the undo manager itself, which also holds what
    /// was registered without the document: it can undo, and its Undo is the addition's own.
    ///
    /// Only for what follows from adding a file. The same commands chosen by hand — Auto-Sync by
    /// Motion in the inspector, a suggested start/finish — never go through here, and neither does
    /// a video's crop to fill the frame (#705).
    func asPartOfAdding(_ ids: some Sequence<InputID>, _ body: () -> Void) {
        guard !foldingIntoAddition, addition.takesIn(ids, at: documentMark), let undoManager, undoManager.canUndo,
            undoManager.undoActionName == addition.name
        else { return body() }
        foldingIntoAddition = true
        body()
        foldingIntoAddition = false
    }
}

// MARK: - What the status line says of a step goes with its Undo (#894)

extension EditorModel {
    /// Says `words` in the status line of the step the app just took for the user — a line-up, a
    /// gap, a crop — so an Undo of that step takes the sentence away and its Redo brings it back
    /// (`StatusNote`). Call it right after the edit.
    func noteStep(_ words: String) {
        statusMessage = words
        statusNote = StatusNote(words, after: document.ledger.latest)
    }

    /// After an Undo or a Redo of the document's undo manager: the status line follows the step
    /// its note spoke of, and says what it said of anything else.
    func statusFollowsUndo(isUndo: Bool) {
        guard statusNote != nil else { return }
        let next = statusNote?.status(afterUndo: isUndo, in: document.ledger, showing: statusMessage)
        if next != statusMessage { statusMessage = next }
    }
}
