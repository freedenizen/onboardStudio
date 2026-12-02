import AppKit
import SwiftUI

/// Lists the window this sits in among the Window menu's open windows, by its title (#758). Put it
/// in the background of a `Window` scene's content; it draws nothing.
///
/// SwiftUI marks the window of a `Window` scene `isExcludedFromWindowsMenu`, as the scene's own
/// command — Window ▸ Logbook (⌃⌘L) — stands for it in the menu. So an open Logbook was never in
/// the list at the menu's foot: after New Project it was behind the editor, and only someone who
/// remembered the command or its key could bring it back. A Mac app lists every open window there,
/// as Xcode lists its Organizer under the command that opens it. Measured on macOS 26.7: the
/// Logbook's window has the title "Logbook" (the toolbar does not show it) and is excluded.
struct WindowsMenuListing: NSViewRepresentable {
    func makeNSView(context: Context) -> ListingView { ListingView() }
    func updateNSView(_ nsView: ListingView, context: Context) { nsView.list() }

    final class ListingView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            list()
            // SwiftUI may mark the window again once it is on screen: list it once it has settled.
            DispatchQueue.main.async { [weak self] in self?.list() }
        }

        func list() {
            guard let window, window.isExcludedFromWindowsMenu, !window.title.isEmpty else { return }
            window.isExcludedFromWindowsMenu = false
            // Taken out of the list already: put it back in, by its title.
            NSApp.addWindowsItem(window, title: window.title, filename: false)
        }

        override var isHidden: Bool {
            get { true }
            set {}
        }
    }
}
