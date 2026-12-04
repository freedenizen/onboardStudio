import AppKit

/// Puts a window right when AppKit leaves it half key (#788).
///
/// A date field's calendar (`NSDatePicker` with `presentsCalendarOverlay`, which is what SwiftUI's
/// `DatePicker` draws in the `.compact` style) closed with Escape makes its window resign key while
/// the app goes on naming that window as its key window: `NSApp.keyWindow` is the window and
/// `isKeyWindow` is false. A click in the window then never makes it key again — the app believes
/// it already is — so lists, tables and text fields ignore clicks and the sidebar greys, until
/// another app is brought forward and this one back. Closing the calendar by clicking outside it
/// does not go this way. Measured on macOS 26.7 with a bare `NSDatePicker` too, so it is AppKit's
/// (FB11812450 reports it from 2022).
///
/// After any window resigns key, once AppKit has finished, this checks for exactly that state and
/// lets the window take up the key status the app already gives it. Anywhere else it does nothing:
/// a window that lost key status to another window, or because the app went to the background,
/// is no longer the app's key window.
@MainActor
enum KeyWindowRepair {
    private static var observer: NSObjectProtocol?

    /// Idempotent. Call once at launch.
    static func install() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { notification in
            guard let window = notification.object as? NSWindow else { return }
            // The calendar closes after its window resigns, in the same turn of the run loop.
            DispatchQueue.main.async { MainActor.assumeIsolated { repair(window) } }
        }
    }

    /// The state the calendar leaves a window in: the active app's key window by the app's
    /// account, and not by its own.
    private static func repair(_ window: NSWindow) {
        guard NSApp.isActive, NSApp.keyWindow === window, !window.isKeyWindow, window.isVisible else { return }
        // `makeKey()` does nothing here: AppKit counts the window as key already. `becomeKey()` is
        // what AppKit calls on a window when it gives it key status; the app has done the giving.
        window.becomeKey()
    }
}
