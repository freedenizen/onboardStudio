import AppKit
import ProjectModel
import UniformTypeIdentifiers

/// Edit ▸ Cut, Copy, Paste and Duplicate for display objects (#893). What a pasted object keeps,
/// and how it is bound in another project, is `Project.paste(_:into:)`; this is the pasteboard
/// and the undo steps around it.
extension EditorModel {
    static let objectsPasteboardType = NSPasteboard.PasteboardType(CopiedObjects.pasteboardType)

    /// Whether Copy and Duplicate have something to take: an object other than the video picture
    /// selected, with no picture tool hiding the overlays.
    var canCopyObjects: Bool { pictureTool == nil && CopiedObjects.canCopy(selectedObjectIDs, from: project) }

    /// Whether the pasteboard holds objects this build can paste, and nothing hides the overlays.
    /// A copied style alone is not objects: Paste Object Style takes that.
    var canPasteObjects: Bool { pictureTool == nil && pasteboardObjects != nil }

    private var pasteboardObjects: CopiedObjects? {
        NSPasteboard.general.data(forType: Self.objectsPasteboardType).flatMap(CopiedObjects.init(data:))
    }

    /// The selected objects onto the pasteboard, locked ones too.
    func copyObjects() {
        guard canCopyObjects else { return }
        write(copied(selectedObjectIDs))
    }

    /// Copies what Delete would take, and takes it: the selected objects that are not locked.
    func cutObjects() {
        guard canCopyObjects else { return }
        let ids = project.removableObjects(selectedObjectIDs)
            .filter { project.displayObject($0)?.kind.isOverlay == true }
        guard !ids.isEmpty else {
            statusMessage = "Locked objects are not cut. Unlock them first (⌘L)."
            return
        }
        write(copied(ids))
        edit("Cut \(project.undoName(forObjects: ids))") { $0.removeObjects(ids) }
        selectedObjectID = nil
    }

    func pasteObjects() {
        guard pictureTool == nil, let copied = pasteboardObjects else { return }
        add(copied, as: "Paste")
    }

    /// Copy and Paste in one step, leaving the pasteboard as it was.
    func duplicateObjects() {
        guard canCopyObjects else { return }
        add(copied(selectedObjectIDs), as: "Duplicate")
    }

    private func copied(_ ids: Set<DisplayObjectID>) -> CopiedObjects {
        let location = self.location
        return CopiedObjects(ids, from: project, source: pasteboardSource) { location.resolve($0) }
    }

    private func write(_ copied: CopiedObjects) {
        guard let data = try? copied.data() else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(data, forType: Self.objectsPasteboardType)
    }

    /// Adds `copied` as one undo step named for what it added — "Paste RPM", "Duplicate 3 Objects" —
    /// and selects it.
    private func add(_ copied: CopiedObjects, as verb: String) {
        let location = self.location
        let destination = PasteDestination(
            editor: pasteboardSource, channels: loaded?.channelSummaries ?? [:], fileURL: fileURL,
            resolve: { location.resolve($0) }, speedUnit: { [self] in speedUnit(for: $0) })
        var after = project
        let ids = after.paste(copied, into: destination)
        guard let first = ids.first else { return }
        edit("\(verb) \(after.undoName(forObjects: Set(ids)))") { $0 = after }
        selectedObjectID = first
        additionalSelection = Set(ids.dropFirst())
        selectedInputID = nil
        selectedSegmentID = nil
        selectedMarkerID = nil
    }
}

extension UTType {
    /// Declared in the app's Info.plist; nothing outside the app reads it.
    nonisolated static let onboardObjects = UTType(exportedAs: CopiedObjects.pasteboardType, conformingTo: .data)
}

extension EditorView {
    /// Runs `action` once SwiftUI has finished with the command that asked for it, and gives
    /// SwiftUI nothing to write: the pasteboard is the action's to fill.
    static func afterwards(_ action: @escaping @MainActor () -> Void) -> [NSItemProvider] {
        DispatchQueue.main.async { MainActor.assumeIsolated { action() } }
        return []
    }
}
