import AppKit
import ProjectModel
import SwiftUI

/// The video that shows a logbook session's coaching (#396, #462).
extension CoachingWindow {
    /// The Logbook's Coach… (#462). A video already open on the session has what the session's numbers alone do not —
    /// Show Me on the picture, Compare in Video — and comes forward behind the window, which finds it.
    static func open(_ openWindow: OpenWindowAction, coaching entry: LogbookEntry) {
        if let editor = ActiveEditor.shared.editor(coaching: entry) {
            ActiveEditor.shared.window(of: editor)?.orderFront(nil)
            ActiveEditor.shared.editor = editor
        }
        open(openWindow, entry: entry)
    }
}

extension CoachingContent {
    /// Where Compare in Video stands while no video is open on the session (#937): one made from it, which the window
    /// then finds open. `nil` with one open, and for a data file the Logbook has no session of, which is in a video.
    var makeVideo: (() -> Void)? {
        guard source.editor == nil, let source = source as? LogbookCoachingSource else { return nil }
        return {
            // Looked for again: a video may have been opened since the window was drawn, and is brought to it.
            if let editor = source.editor {
                if let own = NSApp.keyWindow {
                    ActiveEditor.shared.window(of: editor)?.order(.below, relativeTo: own.windowNumber)
                }
                ActiveEditor.shared.editor = editor
            } else {
                LogbookModel.shared.openAsProject(
                    source.entry, template: LogbookModel.lastTemplate(), then: .coaching)
            }
        }
    }
}
