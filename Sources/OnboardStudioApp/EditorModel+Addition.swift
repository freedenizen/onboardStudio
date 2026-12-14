import AppKit
import Foundation
import ProjectModel

// MARK: - Adding files is one step of Undo (#867)

extension EditorModel {
    /// Runs `body`, an action of the user's that adds files to the project, as one addition: what
    /// the app then does to the files by itself, once they have loaded, is part of its step of
    /// Undo (`FileAddition`). Actions nest; the outermost one stamps the addition.
    func addingFiles(_ body: () -> Void) {
        addition.begin()
        body()
        addition.end(atStep: document.undoSteps)
    }

    /// Whether a file of the last addition still waits for what follows its first reading.
    var addedFileIsPending: Bool {
        let pending =
            [pendingAutoSync, pendingTrackLookup, pendingDetails].compactMap(\.self) + pendingFill
            + pendingLogbook.map(\.id)
        return pending.contains(where: addition.inputs.contains)
    }

    /// The action under way added `id`.
    func noteAdded(_ id: InputID, isData: Bool) { addition.added(id, isData: isData) }

    /// Runs `body` — what the app does by itself to `ids`, files just added — as part of the step
    /// that added them while that step is still the latest (#867): its edits are folded into it,
    /// with no step of their own. Otherwise they are steps of their own, named as they always were.
    ///
    /// Only for what follows from adding a file. The same commands chosen by hand — Auto-Sync by
    /// Motion in the inspector, a suggested start/finish — never go through here.
    func asPartOfAdding(_ ids: some Sequence<InputID>, _ body: () -> Void) {
        guard !foldingIntoAddition, addition.takesIn(ids, atStep: document.undoSteps) else { return body() }
        let before = project
        foldingIntoAddition = true
        body()
        foldingIntoAddition = false
        // A change with no step of Undo does not mark the document edited by itself. It is, by the
        // step that added the file — unless the project was saved meanwhile.
        guard project != before,
            let document = window.flatMap({ NSDocumentController.shared.document(for: $0) }),
            !document.isDocumentEdited
        else { return }
        document.updateChangeCount(.changeDone)
    }
}
