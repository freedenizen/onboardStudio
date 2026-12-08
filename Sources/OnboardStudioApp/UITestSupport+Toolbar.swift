import AppKit

extension UITestSupport {
    /// The Logbook window's toolbar shown as `mode`, as its shortcut menu shows it (#809). AppKit
    /// keeps the choice in the preferences (`NSToolbar Configuration logbook`), so a test that
    /// changes it puts Icon Only back when it ends. With labels the window's minimum grows, and
    /// AppKit widens the window, past the screen's edge on CI's 1,024-point screen, where its
    /// corner cannot be dragged back; so Icon Only also puts back the frame the window had before
    /// labels were shown, once the minimum has come down.
    @MainActor
    static func showLogbookToolbar(_ mode: NSToolbar.DisplayMode) {
        guard
            let window = NSApp.windows.first(where: {
                $0.identifier?.rawValue.hasPrefix(LogbookWindow.windowID) == true || $0.title == "Logbook"
            }), let toolbar = window.toolbar
        else { return }
        if mode == .iconOnly {
            toolbar.displayMode = mode
            guard let frame = logbookFrameBeforeLabels else { return }
            logbookFrameBeforeLabels = nil
            // The column's minimum follows the mode a turn of the run loop later.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { window.setFrame(frame, display: true) }
        } else {
            if logbookFrameBeforeLabels == nil { logbookFrameBeforeLabels = window.frame }
            toolbar.displayMode = mode
        }
    }

    @MainActor private static var logbookFrameBeforeLabels: NSRect?
}
