import AppKit
import SwiftUI

/// Marks the window this sits in as one whose edits are steps of an undo manager that is not its own,
/// so Edit ▸ Undo and Redo there act on them (`UndoMenuState`): the front document's unless another is
/// given. Put it in the background of such a window's content; it draws nothing.
struct DocumentWindowTag: NSViewRepresentable {
    /// What decides which undo manager `manager` finds: when it changes, the menu is told.
    var stamp: AnyHashable = 0
    var manager: UndoMenuState.Provider = { ActiveEditor.shared.editor?.undoManager }
    /// Told the window, for one that needs it.
    var found: (@MainActor (NSWindow) -> Void)?

    func makeNSView(context: Context) -> TagView {
        let view = TagView()
        view.manager = manager
        view.found = found
        view.stamp = stamp
        return view
    }

    func updateNSView(_ view: TagView, context: Context) {
        view.manager = manager
        view.found = found
        guard view.stamp != stamp else { return }
        view.stamp = stamp
        if let window = view.window { UndoMenuState.shared.update(window, manager: view.provider) }
    }

    final class TagView: NSView {
        var stamp: AnyHashable = 0
        var manager: UndoMenuState.Provider = { nil }
        var found: (@MainActor (NSWindow) -> Void)?
        private weak var tagged: NSWindow?

        /// Asks the view each time, so what it was last given is what is used.
        var provider: UndoMenuState.Provider { { [weak self] in self?.manager() } }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let tagged, tagged !== window { UndoMenuState.shared.unregister(tagged) }
            tagged = window
            if let window {
                UndoMenuState.shared.register(window, manager: provider)
                found?(window)
            }
        }

        override var isHidden: Bool {
            get { true }
            set {}
        }
    }
}
