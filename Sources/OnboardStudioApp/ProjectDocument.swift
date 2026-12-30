import Combine
import ProjectModel
import SwiftUI
import UniformTypeIdentifiers
import os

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

    nonisolated func snapshot(contentType: UTType) throws -> Project {
        saveCount.withLock { $0 += 1 }
        return storage
    }

    /// How many times the project has been taken to be written — a save, a Save As, an autosave
    /// elsewhere. What follows an added file is never folded into its step of Undo once the
    /// project has been saved since (#867): the step's undo would then read as back to the saved
    /// file when it is not.
    nonisolated let saveCount = OSAllocatedUnfairLock(initialState: 0)
    var saves: Int { saveCount.withLock { $0 } }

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
    /// The name of the last change registered: what Edit ▸ Undo reads once its step has closed.
    private(set) var lastStepName = ""
    /// The changes registered, as far as Undo and Redo have gone through them: whether the step a
    /// status sentence spoke of is still in place (#894).
    private(set) var ledger = UndoLedger()

    /// Clips entered in the Logbook since they were added (#930), which an Undo of a step taken before that
    /// leaves following; and those an Undo has put a link back on, whose place is to be taken again.
    private var enrolments = ClipEnrolments()
    private var dataEnrolments = DataEnrolments()
    private var moment = 0
    var relinked: Set<InputID> = []
    /// Starts and finishes of runs taken from the Logbook since the window opened (#934), and those an Undo has put
    /// back from before that, for the editor to take again.
    private var takenRuns = TakenRunLines()
    var outOfDateRuns: [InputID: RunLines?] = [:]

    /// Lets clips follow the Logbook, with no step in Undo: the driver added them, and it is part of that.
    func enrol(_ links: [InputID: LogbookClipLink]) {
        enrolments.record(links, in: project, at: moment)
        moment += 1
        apply(nil, name: "Enter in Logbook") { $0.link(links) }
    }

    /// Notes what entering a data file in the Logbook gave it: no step in Undo either, for the same reason.
    func enrol(_ id: InputID, _ link: DataEnrolments.Link) {
        dataEnrolments.record(link, of: id, in: project, at: moment)
        moment += 1
        apply(nil, name: "Enter in Logbook") { $0.link(id, to: link) }
    }

    /// Has the project be `after`, with what its files took from the Logbook (#934): no step in Undo, as it is the
    /// Logbook that changed.
    func follow(_ after: Project, name: String) {
        takenRuns.record(from: project, to: after, at: moment)
        moment += 1
        apply(nil, name: name) { $0 = after }
    }

    /// Applies an edit and registers its inverse with the undo manager.
    func apply(_ undoManager: UndoManager?, name: String, _ edit: (inout Project) -> Void) {
        let before = project
        var after = project
        edit(&after)
        // Another logger's file goes with its session's own, whatever moved that (#936).
        after.seatLoggers()
        guard after != before else { return }
        project = after
        let moment = moment
        if let undoManager {
            self.moment += 1
            undoSteps += 1
            lastStepName = name
            // Only what the undo manager keeps: while a slider drag holds recording off, nothing is.
            // An Undo or a Redo is counted as it runs, below, whether or not it changes anything.
            if undoManager.isUndoRegistrationEnabled, !undoManager.isUndoing, !undoManager.isRedoing {
                ledger.record(.new)
            }
        }
        undoManager?.registerUndo(withTarget: self) { document in
            MainActor.assumeIsolated {
                if let undoManager { document.ledger.record(undoManager.isRedoing ? .redo : .undo) }
                // What happened to the project since — an export — stays: undo takes back edits,
                // not the record that a video was made (#793).
                // So does a file's place in the Logbook, given it since (#930, #933).
                let kept = document.enrolments.restoring(
                    document.dataEnrolments.restoring(before, from: moment), from: moment)
                document.relinked.formUnion(kept.relinked)
                document.outOfDateRuns.merge(document.takenRuns.outOfDate(in: kept.project, from: moment)) { $1 }
                document.apply(undoManager, name: name) { $0 = kept.project.keepingRecords(of: $0) }
            }
        }
        // While a slider drag holds recording off (#634), naming would rename the step before it.
        if undoManager?.isUndoRegistrationEnabled ?? false { undoManager?.setActionName(name) }
    }
}
