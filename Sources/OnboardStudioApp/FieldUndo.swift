import AppKit
import SwiftUI

extension View {
    /// Goes on every `TextField` and `TextEditor`, so that what ⌘Z takes back in it is not used (#1056) and, in one
    /// that keeps what is typed as a draft, so that its undo and the document's go together (#1052). `taken` counts the
    /// times such a field took words nobody typed in it. A `SecureField` needs none of it.
    ///
    /// A field being edited has an undo manager of its own (`NSCellUndoManager`) laid over the document's, for ⌘Z to
    /// take back what is typed. SwiftUI is at odds with it both ways:
    /// - It puts a new value in such a field through the field editor, as typing is, and AppKit records that: a step
    ///   with no name, over the document's last, whose undo put the old words back in the field and changed nothing
    ///   else. So the words the field has recorded are dropped each time it takes some. What was typed before goes
    ///   with them: it is in the document, or was never to be.
    /// - It is not told when ⌘Z changes the words, so what the field is bound to kept what had been taken back, and
    ///   leaving the field, or a sheet's button, used it. So it is told.
    func fieldUndo(taken: Int = 0) -> some View {
        background(FieldUndo(taken: taken).accessibilityHidden(true))
    }
}

/// Finds the field it is behind, as AppKit has it.
private struct FieldUndo: NSViewRepresentable {
    let taken: Int

    final class Anchor: NSView {
        var taken = 0
        /// Whether words are to be dropped once the group they are recorded in has closed.
        private var isWaiting = false
        /// The words in the field as an Undo or a Redo begins.
        private var wordsBefore: String?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard window != nil else { return }
            for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
                center.addObserver(self, selector: #selector(willUndo), name: name, object: nil)
            }
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                center.addObserver(self, selector: #selector(didUndo), name: name, object: nil)
            }
            center.addObserver(
                self, selector: #selector(didCloseGroup), name: .NSUndoManagerDidCloseUndoGroup, object: nil)
        }

        /// The editor of the field this is behind, while it is being edited.
        private var editor: NSTextView? {
            guard let window, let editor = window.firstResponder as? NSTextView,
                convert(bounds, to: nil).intersects(editor.convert(editor.visibleRect, to: nil))
            else { return nil }
            return editor
        }

        @objc private func willUndo() { wordsBefore = editor?.string }

        @objc private func didUndo() {
            defer { wordsBefore = nil }
            guard let wordsBefore, let editor, editor.string != wordsBefore else { return }
            editor.didChangeText()
        }

        @objc private func didCloseGroup() {
            guard isWaiting else { return }
            isWaiting = false
            DispatchQueue.main.async { MainActor.assumeIsolated { self.forgetWords() } }
        }

        /// Drops the words the field has recorded. The document's steps are of other targets than them, and stay.
        ///
        /// Not while their group is open: it would stay as a step of nothing, "Undo" in the menu. SwiftUI puts the words
        /// in between two events, and an app closes the groups of undo steps with its next event, which may be a long
        /// time coming. Closing it here is no way out: AppKit closes it all the same, and throws.
        func forgetWords() {
            isWaiting = false
            guard let editor, let words = editor.textStorage, let undo = editor.undoManager else { return }
            guard undo.groupingLevel == 0 else {
                isWaiting = true
                NSApp.postEmptyEvent()
                return
            }
            editor.breakUndoCoalescing()
            undo.removeAllActions(withTarget: words)
            // Nobody is told of steps dropped, and Edit ▸ Undo may have been named for them.
            UndoMenuState.shared.scheduleRefresh()
        }
    }

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.taken = taken
        return anchor
    }

    /// SwiftUI updates the field in the same pass as this, before or after it: the turn after, it has the words.
    func updateNSView(_ anchor: Anchor, context: Context) {
        guard anchor.taken != taken else { return }
        anchor.taken = taken
        DispatchQueue.main.async { MainActor.assumeIsolated { anchor.forgetWords() } }
    }
}

extension NSApplication {
    /// Has the app go through its event loop once, which closes the open groups of undo steps.
    func postEmptyEvent() {
        let event = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            subtype: 0, data1: 0, data2: 0)
        if let event { postEvent(event, atStart: false) }
    }
}
