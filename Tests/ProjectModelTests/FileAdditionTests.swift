import Foundation
import Testing

@testable import ProjectModel

/// #867: one dropped data file is one step of Undo, *Add Data*, with what the app does to it by
/// itself once it has loaded — the circuit's definition, the sync — folded in. Undo takes the file
/// out with all of it; Redo puts all of it back. Anything done meanwhile, or a save, leaves a late
/// follow-up a step of its own; a video's crop to fill the frame is always one (#705).
@Suite("Adding a file is one step of Undo (#867)")
@MainActor
struct FileAdditionTests {
    /// The editor and its document as far as Undo goes: whole-project snapshots, as
    /// `ProjectDocument.apply` registers them, counting the changes it registers and the saves; and
    /// the fold as `EditorModel.asPartOfAdding` decides it.
    @MainActor
    final class Editor {
        var project = Project()
        var undoSteps = 0
        var saves = 0
        var lastStepName = ""
        var addition = FileAddition()
        var folding = false
        /// `nil`: a window that has no undo manager yet.
        var undo: UndoManager? = UndoManager()

        init() { undo?.groupsByEvent = false }

        var mark: FileAddition.Mark { FileAddition.Mark(step: undoSteps, saves: saves) }

        func apply(_ undoManager: UndoManager?, name: String, _ edit: (inout Project) -> Void) {
            let before = project
            var after = project
            edit(&after)
            guard after != before else { return }
            project = after
            if let undoManager {
                undoSteps += 1
                lastStepName = name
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
            if let undo, undo.groupingLevel > 0 { undo.endUndoGrouping() }
        }

        /// `EditorModel.addingFiles`.
        func addingFiles(_ body: () -> Void) {
            addition.begin(at: mark)
            body()
            addition.end(at: mark, name: lastStepName)
        }

        /// `EditorModel.addDataInput`.
        func addData(_ input: Input) {
            addingFiles {
                edit("Add Data") { $0.inputs.append(input) }
                addition.added(input.id, isData: true)
            }
        }

        func addVideo(_ input: Input) {
            addingFiles {
                edit("Add Video") { $0.inputs.append(input) }
                addition.added(input.id, isData: false)
            }
        }

        /// `EditorModel.asPartOfAdding`.
        func asPartOfAdding(_ ids: [InputID], _ body: () -> Void) {
            guard addition.takesIn(ids, at: mark), let undo, undo.canUndo, undo.undoActionName == addition.name
            else { return body() }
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

        /// A video's crop: never folded, after the data's follow-ups.
        func fillTheFrame(_ id: InputID) {
            event { updateInput(id, name: "Fill the Frame") { $0.label = "cropped" } }
        }

        /// The names Edit ▸ Undo reads, latest first, undoing to the bottom and redoing back.
        func undoNames() -> [String] {
            guard let undo else { return [] }
            var names: [String] = []
            while undo.canUndo {
                names.append(undo.undoActionName)
                undo.undo()
            }
            while undo.canRedo { undo.redo() }
            return names
        }
    }

    static func data(_ name: String = "log") -> Input {
        Input(label: name, source: MediaReference(path: "\(name).csv"), kind: .data(DataInputSettings()))
    }

    static func video(_ name: String = "clip") -> Input {
        Input(label: name, source: MediaReference(path: "\(name).mp4"), kind: .video(VideoInputSettings()))
    }

    @Test func aDroppedDataFileIsOneStepWithWhatFollowsIt() throws {
        let editor = Editor()
        let undo = try #require(editor.undo)
        let file = Self.data()
        editor.event { editor.addData(file) }
        editor.followUps(of: file.id)

        #expect(undo.undoActionName == "Add Data")
        #expect(editor.project.inputs.first?.label == "with its definition")
        #expect(editor.project.inputs.first?.sync.offsetInProject == 12)

        // One Undo takes the file out, with its definition and its sync; nothing is left to undo.
        undo.undo()
        #expect(editor.project.inputs.isEmpty)
        #expect(!undo.canUndo)
        #expect(undo.redoActionName == "Add Data")

        // One Redo puts all three back.
        undo.redo()
        #expect(editor.project.inputs.count == 1)
        #expect(editor.project.inputs.first?.label == "with its definition")
        #expect(editor.project.inputs.first?.sync.offsetInProject == 12)
        #expect(undo.undoActionName == "Add Data")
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
        #expect(editor.undoNames() == ["Auto-Sync by Motion", "Apply Track Definition", "Change Track", "Add Data"])
    }

    @Test func anUndoMeanwhileClosesTheAddition() throws {
        let editor = Editor()
        let undo = try #require(editor.undo)
        let file = Self.data()
        editor.event { editor.addData(file) }
        undo.undo()
        undo.redo()
        // Redo put the file back as a step of its own; what arrives now is its own too.
        #expect(!editor.addition.takesIn([file.id], at: editor.mark))
    }

    @Test func aSaveMeanwhileLeavesALateFollowUpAStepOfItsOwn() {
        let editor = Editor()
        let file = Self.data()
        editor.event { editor.addData(file) }
        // ⌘S before the file has loaded. Folded, Undo Add Data would read as back to the saved file.
        editor.saves += 1
        editor.followUps(of: file.id)
        #expect(editor.undoNames() == ["Auto-Sync by Motion", "Apply Track Definition", "Add Data"])
    }

    @Test func anAdditionThatRegisteredNoStepFoldsNothing() {
        // A project made from a session before its window had an undo manager.
        let editor = Editor()
        let undo = editor.undo
        editor.undo = nil
        let file = Self.data()
        editor.event { editor.addData(file) }
        editor.undo = undo
        #expect(!editor.addition.takesIn([file.id], at: editor.mark))
        // Its follow-ups are steps, which mark the document edited.
        editor.followUps(of: file.id)
        #expect(editor.undoNames() == ["Auto-Sync by Motion", "Apply Track Definition"])
    }

    @Test func aStepRegisteredOutsideTheDocumentLeavesTheFollowUpsTheirOwn() throws {
        let editor = Editor()
        let undo = try #require(editor.undo)
        let file = Self.data()
        editor.event { editor.addData(file) }
        // Something registered with the undo manager without going through the document.
        undo.beginUndoGrouping()
        undo.registerUndo(withTarget: editor) { _ in }
        undo.setActionName("Something Else")
        undo.endUndoGrouping()
        editor.followUps(of: file.id)
        #expect(editor.undoNames().prefix(2) == ["Auto-Sync by Motion", "Apply Track Definition"])
    }

    @Test func aVideoDroppedWithADataFileIsOneStepAndItsCropAnother() throws {
        let editor = Editor()
        let undo = try #require(editor.undo)
        let file = Self.data()
        let clip = Self.video()
        editor.event {
            editor.addingFiles {
                editor.addData(file)
                editor.addVideo(clip)
            }
        }
        editor.followUps(of: file.id)
        // The crop, after the data's follow-ups have folded: a step of its own (#705).
        editor.fillTheFrame(clip.id)

        #expect(undo.undoActionName == "Fill the Frame")
        undo.undo()
        #expect(editor.project.inputs.map(\.label) == ["with its definition", "clip"])
        #expect(undo.undoActionName == "Add Video")
        undo.undo()
        #expect(editor.project.inputs.isEmpty)
        #expect(!undo.canUndo)
        undo.redo()
        #expect(editor.project.inputs.map(\.label) == ["with its definition", "clip"])
        #expect(editor.project.inputs.first?.sync.offsetInProject == 12)
    }

    @Test func aFileAddedByAnEarlierActionIsNotTakenIn() {
        var addition = FileAddition()
        let first = InputID()
        let second = InputID()
        addition.begin(at: .init(step: 0, saves: 0))
        addition.added(first, isData: true)
        addition.end(at: .init(step: 1, saves: 0), name: "Add Data")
        addition.begin(at: .init(step: 1, saves: 0))
        addition.added(second, isData: true)
        addition.end(at: .init(step: 2, saves: 0), name: "Add Data")
        let now = FileAddition.Mark(step: 2, saves: 0)
        #expect(addition.takesIn([second], at: now))
        #expect(!addition.takesIn([first], at: now))
        #expect(!addition.takesIn([first, second], at: now))
        #expect(!addition.takesIn([InputID](), at: now))
        // Saved since, or another step since: not the latest.
        #expect(!addition.takesIn([second], at: .init(step: 2, saves: 1)))
        #expect(!addition.takesIn([second], at: .init(step: 3, saves: 0)))
    }

    @Test func aVideoByItselfIsNotAnAdditionToFoldInto() {
        var addition = FileAddition()
        let clip = InputID()
        addition.begin(at: .init(step: 0, saves: 0))
        addition.added(clip, isData: false)
        addition.end(at: .init(step: 1, saves: 0), name: "Add Video")
        #expect(!addition.takesIn([clip], at: .init(step: 1, saves: 0)))
    }
}
