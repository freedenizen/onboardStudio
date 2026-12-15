import Foundation
import Testing

@testable import ProjectModel

/// #894: what the status line says of a step the app took for the user goes with that step's Undo
/// and comes back with its Redo; whatever else the line says stays through any Undo.
@Suite("The status line's note goes with its step (#894)")
@MainActor
struct StatusNoteTests {
    /// The editor as far as this goes: whole-project snapshots registered with an undo manager, as
    /// `ProjectDocument.apply` does, and the status line as `EditorModel` keeps it.
    @MainActor
    final class Editor {
        var project = Project()
        var statusMessage: String?
        var note: StatusNote?
        let undo = UndoManager()

        init() { undo.groupsByEvent = false }

        func apply(_ edit: (inout Project) -> Void) {
            let before = project
            edit(&project)
            undo.beginUndoGrouping()
            register(restoring: before)
            undo.endUndoGrouping()
        }

        private func register(restoring snapshot: Project) {
            undo.registerUndo(withTarget: self) { editor in
                MainActor.assumeIsolated {
                    let now = editor.project
                    editor.project = snapshot
                    editor.register(restoring: now)
                }
            }
        }

        /// `EditorModel.noteStep`.
        func noteStep(_ words: String) {
            statusMessage = words
            note = StatusNote(words, after: project)
        }

        /// Edit ▸ Undo, then `EditorModel.statusFollowsUndo`.
        func undoStep() {
            undo.undo()
            follow(isUndo: true)
        }

        func redoStep() {
            undo.redo()
            follow(isUndo: false)
        }

        private func follow(isUndo: Bool) {
            guard let note else { return }
            statusMessage = note.status(afterUndo: isUndo, of: project, showing: statusMessage)
        }
    }

    let lineUp = "Lined up by Speed: data begins 2.00 s after video (match 0.91)."

    @Test("the note of a step goes with that step's Undo and comes back with its Redo")
    func noteGoesWithItsStep() {
        let editor = Editor()
        editor.apply { $0.settings.frameRate = 25 }
        editor.noteStep(lineUp)

        editor.undoStep()
        #expect(editor.statusMessage == nil)
        editor.redoStep()
        #expect(editor.statusMessage == lineUp)
    }

    @Test("an Undo of a later step leaves the note of the step it did not take back")
    func laterUndoKeepsTheNote() {
        let editor = Editor()
        editor.apply { $0.settings.frameRate = 25 }
        editor.noteStep(lineUp)
        editor.apply { $0.settings.frameRate = 50 }  // a nudge of something else

        editor.undoStep()
        #expect(editor.statusMessage == lineUp)
        editor.undoStep()
        #expect(editor.statusMessage == nil)
    }

    @Test("a message that is not a step's note survives any Undo")
    func unrelatedMessageSurvivesUndo() {
        let editor = Editor()
        editor.apply { $0.settings.frameRate = 25 }
        editor.noteStep(lineUp)
        let refusal = "track.mp3 was not added: it is not a data file this app reads."
        editor.statusMessage = refusal
        editor.apply { $0.settings.frameRate = 50 }

        editor.undoStep()
        #expect(editor.statusMessage == refusal)
        editor.undoStep()
        #expect(editor.statusMessage == refusal)
        // Redo does not put the old note over what the line says now.
        editor.redoStep()
        #expect(editor.statusMessage == refusal)
    }

    @Test("with no note, Undo and Redo leave the status line alone")
    func noNoteNoChange() {
        let editor = Editor()
        editor.statusMessage = "Exported."
        editor.apply { $0.settings.frameRate = 25 }
        editor.undoStep()
        editor.redoStep()
        #expect(editor.statusMessage == "Exported.")
    }
}
