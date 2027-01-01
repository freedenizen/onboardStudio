import Foundation
import Testing

@testable import ProjectModel

/// #894: what the status line says of a step the app took for the user goes with that step's Undo
/// and comes back with its Redo, however many later steps are undone and redone first; whatever
/// else the line says stays through any Undo.
@Suite("The status line's note goes with its step (#894)")
@MainActor
struct StatusNoteTests {
    /// The editor as far as this goes: whole-project snapshots registered with an undo manager and
    /// counted in a ledger, as `ProjectDocument.apply` does them, and the status line as
    /// `EditorModel.noteStep` and `statusFollowsUndo` keep it.
    @MainActor
    final class Editor {
        var project = Project()
        var ledger = UndoLedger()
        var statusMessage: String?
        var note: StatusNote?
        let undo = UndoManager()

        init() { undo.groupsByEvent = false }

        /// One step of Undo of `changes` changes, as one event's edits are.
        func step(changes: Int = 1, folded: Bool = false) {
            undo.beginUndoGrouping()
            for _ in 0..<changes { apply(folded ? nil : undo) { $0.settings.frameRate += 1 } }
            undo.endUndoGrouping()
        }

        /// A change folded into the step before it: no action of its own (`asPartOfAdding`).
        func fold() { apply(nil) { $0.settings.frameRate += 1 } }

        private func apply(_ manager: UndoManager?, _ edit: (inout Project) -> Void) {
            let before = project
            edit(&project)
            guard let manager else { return }
            if !manager.isUndoing, !manager.isRedoing { ledger.record(.new) }
            manager.registerUndo(withTarget: self) { editor in
                MainActor.assumeIsolated {
                    editor.ledger.record(manager.isRedoing ? .redo : .undo)
                    editor.apply(manager) { $0 = before }
                }
            }
        }

        func noteStep(_ words: String) {
            statusMessage = words
            note = StatusNote(words, after: ledger.latest)
        }

        func undoStep() {
            undo.undo()
            follow(isUndo: true)
        }

        func redoStep() {
            undo.redo()
            follow(isUndo: false)
        }

        private func follow(isUndo: Bool) {
            guard note != nil else { return }
            statusMessage = note?.status(afterUndo: isUndo, in: ledger, showing: statusMessage)
        }
    }

    let lineUp = "Lined up by Speed: data begins 2.00 s after video (match 0.91)."

    @Test("the note of a step goes with that step's Undo and comes back with its Redo")
    func noteGoesWithItsStep() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)

        editor.undoStep()
        #expect(editor.statusMessage == nil)
        editor.redoStep()
        #expect(editor.statusMessage == lineUp)
    }

    @Test("undoing later steps one by one leaves the note until its own step is undone")
    func laterUndosKeepTheNote() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)
        editor.step()  // a gauge moved
        editor.step(changes: 2)  // another, in a step of two changes

        editor.undoStep()
        #expect(editor.statusMessage == lineUp)
        editor.undoStep()
        #expect(editor.statusMessage == lineUp)
        editor.undoStep()
        #expect(editor.statusMessage == nil)
        editor.redoStep()
        #expect(editor.statusMessage == lineUp)
    }

    @Test("Redo of a step before the note's does not bring the note back")
    func redoOfAnEarlierStepLeavesItGone() {
        let editor = Editor()
        editor.step()
        editor.step()
        editor.noteStep(lineUp)

        editor.undoStep()
        editor.undoStep()
        #expect(editor.statusMessage == nil)
        editor.redoStep()
        #expect(editor.statusMessage == nil, "Back before the note's own step was redone")
        editor.redoStep()
        #expect(editor.statusMessage == lineUp)
    }

    @Test("a new step made after the note's was undone leaves it gone for good")
    func aNewStepForgetsTheNote() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)
        editor.undoStep()
        editor.step()  // the Redo that could have brought it back is gone
        editor.undoStep()
        editor.redoStep()
        #expect(editor.statusMessage == nil)
    }

    @Test("a note folded into the step that added the file goes with that step")
    func foldedNoteGoesWithTheAddition() {
        let editor = Editor()
        editor.step()  // Add Data
        editor.fold()  // its line-up, once the file has loaded
        editor.noteStep(lineUp)
        editor.step()  // a gauge moved

        editor.undoStep()
        #expect(editor.statusMessage == lineUp)
        editor.undoStep()
        #expect(editor.statusMessage == nil)
        editor.redoStep()
        #expect(editor.statusMessage == lineUp)
    }

    @Test("words the driver closed do not come back with a later Undo and Redo")
    func dismissedNoteStaysGone() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)
        editor.statusMessage = nil  // the status line's close button
        editor.step()  // a gauge moved

        editor.undoStep()
        #expect(editor.statusMessage == nil)
        editor.redoStep()
        #expect(editor.statusMessage == nil, "The closed sentence came back")
    }

    @Test("words another message replaced do not come back once that one is closed")
    func replacedNoteStaysGone() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)
        editor.statusMessage = "Exported."
        editor.statusMessage = nil
        editor.step()
        editor.undoStep()
        editor.redoStep()
        #expect(editor.statusMessage == nil)
    }

    @Test("a message that is not a step's note survives any Undo")
    func unrelatedMessageSurvivesUndo() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)
        let refusal = "track.mp3 was not added: it is not a data file this app reads."
        editor.statusMessage = refusal
        editor.step()

        editor.undoStep()
        #expect(editor.statusMessage == refusal)
        editor.undoStep()
        #expect(editor.statusMessage == refusal)
        // Redo does not put the old note over what the line says now.
        editor.redoStep()
        #expect(editor.statusMessage == refusal)
    }

    @Test("the ledger follows the undo manager's actions")
    func ledger() {
        var ledger = UndoLedger()
        #expect(ledger.latest == nil)
        #expect(ledger.holds(nil))
        ledger.record(.new)
        ledger.record(.new)
        let second = ledger.latest
        ledger.record(.undo)
        #expect(!ledger.holds(second))
        ledger.record(.redo)
        #expect(ledger.holds(second))
        ledger.record(.undo)
        ledger.record(.new)
        ledger.record(.redo)  // nothing left to redo
        #expect(!ledger.holds(second))
    }

    /// A sentence said before the note and of no step (#1089) stays through the Undo of the note's, and the Redo puts the
    /// note back after it.
    @Test func aSentenceOfNoStepStays() {
        let editor = Editor()
        editor.step()
        editor.noteStep(lineUp)
        editor.note = editor.note?.following("Left out B.MP4.")
        editor.statusMessage = "Left out B.MP4. " + lineUp
        editor.undoStep()
        #expect(editor.statusMessage == "Left out B.MP4.")
        editor.redoStep()
        #expect(editor.statusMessage == "Left out B.MP4. " + lineUp)
        editor.undoStep()
        editor.statusMessage = nil
        editor.redoStep()
        #expect(editor.statusMessage == nil, "the line was closed")
    }
}
