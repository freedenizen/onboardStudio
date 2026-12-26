import AppKit

/// The windows' frames under the UI tests, which run on the app's real preferences: AppKit keeps each window's frame
/// there (`NSWindow Frame logbook`), so one left off the screen by a test spoilt the next test and the Mac's own.
extension UITestSupport {
    nonisolated private static let framePrefix = "NSWindow Frame "

    /// Keeps the saved frames as this launch found them, whatever a test does and however it ends: one that is
    /// written is put back at once, while the app runs, as it may be killed at any time. The windows themselves are
    /// moved and sized as ever.
    static func keepWindowFrames() {
        guard isActive, frameKeeper == nil else { return }
        let found = savedFrames()
        frameKeeper = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: nil
        ) { _ in
            let now = savedFrames()
            // Writing one brings the next notification, which finds nothing to put back.
            for (key, frame) in now where found[key] != frame {
                if let earlier = found[key] {
                    UserDefaults.standard.set(earlier, forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }
        }
    }

    private static var frameKeeper: (any NSObjectProtocol)?

    nonisolated private static func savedFrames() -> [String: String] {
        let domain = Bundle.main.bundleIdentifier.flatMap(UserDefaults.standard.persistentDomain(forName:)) ?? [:]
        return domain.filter { $0.key.hasPrefix(framePrefix) }.compactMapValues { $0 as? String }
    }

    /// Called when the Logbook's window appears: `-logbookFrame 1000x620` gives it that size, in code, as a corner
    /// that is off the screen or under a sheet cannot be dragged; and any other is brought onto the screen.
    static func logbookAppeared() {
        guard isActive else { return }
        let size = UserDefaults.standard.string(forKey: "logbookFrame")?.split(separator: "x").compactMap { Double($0) }
        DispatchQueue.main.async {
            guard let window = logbookWindow, let visible = (window.screen ?? NSScreen.main)?.visibleFrame else {
                return
            }
            var frame = window.frame
            if let size, size.count == 2 {
                // From its top, where the title bar is.
                frame = NSRect(x: frame.minX, y: frame.maxY - size[1], width: size[0], height: size[1])
            }
            let fitted = fit(frame, in: visible)
            if fitted != window.frame { window.setFrame(fitted, display: true) }
        }
    }

    static var logbookWindow: NSWindow? {
        NSApp.windows.first {
            $0.identifier?.rawValue.hasPrefix(LogbookWindow.windowID) == true || $0.title == "Logbook"
        }
    }

    /// `frame` moved onto the screen, and no larger than it.
    static func fit(_ frame: NSRect, in visible: NSRect) -> NSRect {
        let size = NSSize(width: min(frame.width, visible.width), height: min(frame.height, visible.height))
        return NSRect(
            x: max(visible.minX, min(frame.minX, visible.maxX - size.width)),
            y: max(visible.minY, min(frame.minY, visible.maxY - size.height)), width: size.width, height: size.height)
    }
}
