import Foundation
import Testing

@testable import ProjectModel

/// #867: one dropped data file is one step of Undo, *Add Data*, with what the app does to it by
/// itself once it has loaded — the circuit's definition, the sync — folded in. Undo takes the file
/// out with all of it; Redo puts all of it back. Anything done meanwhile leaves a late follow-up a
/// step of its own.
@Suite("Adding a file is one step of Undo (#867)")
@MainActor
struct FileAdditionTests {
    /// The editor and its document as far as Undo goes: whole-project snapshots, as
    /// `ProjectDocument.apply` registers them, counting the changes it registers.
    @MainActor
    final class Editor {
        var project = Project()
        var undoSteps = 0
        var addition = FileAddition()
        var folding = false
        let undo = UndoManager()

        init() { undo.groupsByEvent = false }

        func apply(_ undoManager: UndoManager?, name: String, _ edit: (inout Project) -> Void) {
            let before = project
            var after = project
            edit(&after)
            guard after != before else { return }
            project = after
            if let undoManager {
                undoSteps += 1
                // As the undo manager groups by event: a group begun by the event's first change.
                if undoManager.groupingLevel == 0, !undoManager.isUndoing, !undoManager.isRedoing {
                    undoManager.beginUndoGrouping()
                }
            }
            undoManager?.registerUndo(withTarget: self) { editor in
                MainActor.assumeIsolated { editor.apply(undoManager, name: name) { $0 = before } }
            }
            undoManager?.setActionName(name)
        }

        /// `EditorModel.edit`.
        func edit(_ name: String, _ change: (inout Project) -> Void) {
            apply(folding ? nil : undo, name: name, change)
        }

        /// One event of the user's: the changes it registers are one group of the undo manager.
        func event(_ body: () -> Void) {
            body()
            if undo.groupingLevel > 0 { undo.endUndoGrouping() }
        }

        /// `EditorModel.addingFiles` and `addDataInput`.
        func addData(_ input: Input) {
            addition.begin()
            edit("Add Data") { $0.inputs.append(input) }
            addition.added(input.id, isData: true)
            addition.end(atStep: undoSteps)
        }

        func addVideo(_ input: Input) {
            addition.begin()
            edit("Add Video") { $0.inputs.append(input) }
            addition.added(input.id, isData: false)
            addition.end(atStep: undoSteps)
        }

        /// `EditorModel.asPartOfAdding`.
        func asPartOfAdding(_ ids: [InputID], _ body: () -> Void) {
            guard addition.takesIn(ids, atStep: undoSteps) else { return body() }
            folding = true
            body()
            folding = false
        }

        func updateInput(_ id: InputID, name: String, _ change: (inout Input) -> Void) {
            edit(name) { project in
                guard let index = project.inputs.firstIndex(where: { $0.id == id }) else { return }
                change(&project.inputs[index])
            }
        }

        /// What arrives once the file has loaded: the circuit's definition, then the sync.
        func followUps(of id: InputID) {
            event {
                asPartOfAdding([id]) {
                    updateInput(id, name: "Apply Track Definition") { $0.label = "with its definition" }
                }
            }
            event {
                asPartOfAdding([id]) { updateInput(id, name: "Auto-Sync by Motion") { $0.sync.offsetInProject = 12 } }
            }
        }
    }

    static func data(_ name: String = "log") -> Input {
        Input(label: name, source: MediaReference(path: "\(name).csv"), kind: .data(DataInputSettings()))
    }

    static func video(_ name: String = "clip") -> Input {
        Input(label: name, source: MediaReference(path: "\(name).mp4"), kind: .video(VideoInputSettings()))
    }

    @Test func aDroppedDataFileIsOneStepWithWhatFollowsIt() {
        let editor = Editor()
        let file = Self.data()
        editor.event { editor.addData(file) }
        editor.followUps(of: file.id)

        #expect(editor.undo.undoActionName == "Add Data")
        #expect(editor.project.inputs.first?.label == "with its definition")
        #expect(editor.project.inputs.first?.sync.offsetInProject == 12)

        // One Undo takes the file out, with its definition and its sync; nothing is left to undo.
        editor.undo.undo()
        #expect(editor.project.inputs.isEmpty)
        #expect(!editor.undo.canUndo)
        #expect(editor.undo.redoActionName == "Add Data")

        // One Redo puts all three back.
        editor.undo.redo()
        #expect(editor.project.inputs.count == 1)
        #expect(editor.project.inputs.first?.label == "with its definition")
        #expect(editor.project.inputs.first?.sync.offsetInProject == 12)
        #expect(editor.undo.undoActionName == "Add Data")
    }

    @Test func somethingDoneMeanwhileLeavesALateFollowUpAStepOfItsOwn() {
        let editor = Editor()
        let file = Self.data()
        editor.event { editor.addData(file) }
        // The user renames the project before the file has loaded.
        editor.event { editor.edit("Change Track") { $0.details.track = "Somewhere" } }
        editor.followUps(of: file.id)

        // Each is a step of its own, named as it always was: folded, the undo of the rename would
        // have restored a project from before them.
        #expect(editor.undo.undoActionName == "Auto-Sync by Motion")
        editor.undo.undo()
        #expect(editor.undo.undoActionName == "Apply Track Definition")
        #expect(editor.project.inputs.first?.label == "with its definition")
        editor.undo.undo()
        #expect(editor.undo.undoActionName == "Change Track")
    }

    @Test func anUndoMeanwhileClosesTheAddition() {
        let editor = Editor()
        let file = Self.data()
        editor.event { editor.addData(file) }
        editor.undo.undo()
        editor.undo.redo()
        // Redo put the file back as a step of its own; what arrives now is its own too.
        #expect(!editor.addition.takesIn([file.id], atStep: editor.undoSteps))
    }

    @Test func aVideoDroppedWithADataFileIsOneStepWithWhatFollowsBoth() {
        let editor = Editor()
        let file = Self.data()
        let clip = Self.video()
        editor.event {
            editor.addition.begin()
            editor.addData(file)
            editor.addVideo(clip)
            editor.addition.end(atStep: editor.undoSteps)
        }
        // The video's crop to fill the frame, then the data's follow-ups.
        editor.event {
            editor.asPartOfAdding([clip.id]) {
                editor.updateInput(clip.id, name: "Fill the Frame") { $0.label = "cropped" }
            }
        }
        editor.followUps(of: file.id)
        editor.undo.undo()
        #expect(editor.project.inputs.isEmpty)
        #expect(!editor.undo.canUndo)
        editor.undo.redo()
        #expect(editor.project.inputs.map(\.label) == ["with its definition", "cropped"])
    }

    @Test func aVideoByItselfKeepsItsFollowUpsAsStepsOfTheirOwn() {
        let editor = Editor()
        let clip = Self.video()
        editor.event { editor.addVideo(clip) }
        editor.event {
            editor.asPartOfAdding([clip.id]) {
                editor.updateInput(clip.id, name: "Fill the Frame") { $0.label = "cropped" }
            }
        }
        #expect(editor.undo.undoActionName == "Fill the Frame")
    }

    @Test func aFileAddedByAnEarlierActionIsNotTakenIn() {
        var addition = FileAddition()
        let first = InputID()
        let second = InputID()
        addition.begin()
        addition.added(first, isData: true)
        addition.end(atStep: 1)
        addition.begin()
        addition.added(second, isData: true)
        addition.end(atStep: 2)
        #expect(addition.takesIn([second], atStep: 2))
        #expect(!addition.takesIn([first], atStep: 2))
        #expect(!addition.takesIn([first, second], atStep: 2))
        #expect(!addition.takesIn([InputID](), atStep: 2))
        // While an action is still adding, nothing is folded.
        addition.begin()
        #expect(!addition.takesIn([second], atStep: 2))
    }
}
