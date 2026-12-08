import AppKit
import SwiftUI

/// Reads how the window's toolbar shows its items — icons, icons and text, or text — and follows it
/// as the user changes it from the toolbar's shortcut menu or View ▸ Customize Toolbar… (#809).
/// The Logbook sizes the list's column by it: on macOS 26.7 a column too narrow for its toolbar
/// items lets them run on over the next column instead of putting them in the overflow menu.
struct ToolbarDisplayModeReader: NSViewRepresentable {
    let changed: (NSToolbar.DisplayMode) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.changed = changed
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) { view.changed = changed }

    final class ReaderView: NSView {
        var changed: (NSToolbar.DisplayMode) -> Void = { _ in }
        private var shown: NSToolbar.DisplayMode?
        private var toolbarObservation: NSKeyValueObservation?
        private var modeObservation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            toolbarObservation = nil
            modeObservation = nil
            guard let window else { return }
            // SwiftUI gives the window its toolbar after this view joins it, and may give it another.
            toolbarObservation = window.observe(\.toolbar, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.follow() }
            }
        }

        private func follow() {
            guard let toolbar = window?.toolbar else { return }
            modeObservation = toolbar.observe(\.displayMode, options: [.initial, .new]) { [weak self] _, _ in
                // Not during the update that changed it: the mode becomes the view's state.
                DispatchQueue.main.async { self?.report() }
            }
        }

        private func report() {
            guard let mode = window?.toolbar?.displayMode, mode != shown else { return }
            shown = mode
            changed(mode)
        }
    }
}
