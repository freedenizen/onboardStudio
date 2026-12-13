import AppKit
import ProjectModel

/// What a project is called, before it is saved and in what it exports (#481, #467).
extension EditorModel {
    /// What this project is called until it is saved: the session it was made from, else its
    /// Details when they say where or when; `nil` leaves it "Untitled" (#481).
    var untitledName: String? { ProjectNaming.untitledName(of: project) }

    /// Calls the project by the session it was made from until it is saved (#481). Kept in the
    /// document, not the editor, so it outlives the app ending (#845); a record, not an edit.
    func nameAfterSession(_ name: String) {
        if document.record({ $0.draftName = name }) { syncFromDocument() }
    }

    /// The project has a file — saved for the first time, saved elsewhere, or opened from one — so
    /// the session's name is let go (#845): the file names it now. A record, not an edit: the
    /// document is not marked edited, and the file drops the name when it is next saved.
    func forgetDraftNameOnceFiled() {
        let kept = ProjectNaming.draftName(of: project, hasFile: true)
        guard kept != project.draftName, document.record({ $0.draftName = kept }) else { return }
        syncFromDocument()
    }

    /// Said once, when the project's window opens on the unsaved changes the app was holding when
    /// it ended (#845): AppKit reopens such a project from its autosaved copy, with no word.
    func noteBroughtBack() {
        statusMessage = "Brought back with the unsaved changes it had when the app ended; save it to keep them."
    }

    /// What a video exported from this project is called, before its extension (#467): the
    /// project's file once it is saved, else what its window is called.
    var exportBaseName: String {
        let document = window.flatMap { NSDocumentController.shared.document(for: $0) }
        if let url = document?.fileURL ?? fileURL {
            return ProjectNaming.fileName(url.deletingPathExtension().lastPathComponent)
        }
        return ProjectNaming.fileName(document?.displayName ?? untitledName ?? "Untitled")
    }
}
