import Combine
import ProjectModel
import SwiftUI
import UniformTypeIdentifiers

/// The document: a value-type `Project` with undo via snapshots.
///
/// SwiftUI's document machinery calls `init(configuration:)`, `snapshot` and `fileWrapper` off the
/// main actor, so the stored value is `nonisolated(unsafe)`; every mutation goes through `apply`,
/// which is main-actor only, and reads from SwiftUI happen on the main actor via `project`.
@MainActor
final class ProjectDocument: ReferenceFileDocument, @unchecked Sendable {
    typealias Snapshot = Project

    /// Pre-rename projects stay readable; saving always writes the current type, so opening an
    /// old project and saving it migrates the document in place.
    nonisolated static let readableContentTypes: [UTType] = [.onboardProject, .legacyOverlayProject]
    nonisolated static let writableContentTypes: [UTType] = [.onboardProject]

    nonisolated(unsafe) let objectWillChange = ObservableObjectPublisher()
    nonisolated(unsafe) private var storage: Project

    var project: Project {
        get { storage }
        set {
            objectWillChange.send()
            storage = newValue
        }
    }

    nonisolated init(project: Project = Project()) {
        storage = project
    }

    nonisolated init(configuration: ReadConfiguration) throws {
        storage = try ProjectPackage.read(configuration.file)
    }

    nonisolated func snapshot(contentType: UTType) throws -> Project { storage }

    nonisolated func fileWrapper(snapshot: Project, configuration: WriteConfiguration) throws -> FileWrapper {
        try ProjectPackage.write(snapshot, existing: configuration.existingFile)
    }

    /// Notes what happened to the project — a video exported from it — with no step in Undo, which
    /// would offer to take back an export that cannot be (#793). Returns whether anything
    /// changed; the caller marks the document edited so the record is saved.
    func record(_ change: (inout Project) -> Void) -> Bool {
        var after = project
        change(&after)
        guard after != project else { return false }
        project = after
        return true
    }

    /// How many changes have been registered with an undo manager, Undo's and Redo's included: the
    /// count `FileAddition` asks of, to tell whether the step that added a file is still the latest
    /// (#867). A change applied with none adds nothing.
    private(set) var undoSteps = 0

    /// Applies an edit and registers its inverse with the undo manager.
    func apply(_ undoManager: UndoManager?, name: String, _ edit: (inout Project) -> Void) {
        let before = project
        var after = project
        edit(&after)
        guard after != before else { return }
        project = after
        if undoManager != nil { undoSteps += 1 }
        undoManager?.registerUndo(withTarget: self) { document in
            MainActor.assumeIsolated {
                // What happened to the project since — an export — stays: undo takes back edits,
                // not the record that a video was made (#793).
                document.apply(undoManager, name: name) { $0 = before.keepingRecords(of: $0) }
            }
        }
        // While a slider drag holds recording off (#634), naming would rename the step before it.
        if undoManager?.isUndoRegistrationEnabled ?? false { undoManager?.setActionName(name) }
    }
}
