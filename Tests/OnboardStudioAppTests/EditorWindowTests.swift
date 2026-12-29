import AppKit
import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// The editor in a window with its title bar and toolbar, which is not seen (#935). Without a toolbar none of this
/// shows: a window counts it into its least height, and with one split view in another it was counted three times.
@MainActor
@Suite("The editor's window on a small screen (#935)", .serialized)
struct EditorWindowTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    /// What a screen of 1,024 × 768 points leaves a window between the menu bar and the Dock, as CI's does.
    private static let room = CGSize(width: 1_024, height: 674)

    /// The editor's window as the app opens it: the content goes under the title bar and the toolbar.
    private static func window(_ editor: EditorModel) throws -> NSWindow {
        let preferences = try #require(UserDefaults(suiteName: "EditorWindowTests"))
        preferences.removePersistentDomain(forName: "EditorWindowTests")
        let host = NSHostingController(
            rootView: EditorSplit(editor: editor)
                .toolbar { EditorToolbar(editor: editor) }
                .overlay { TourOverlay(editor: editor) }
                .defaultAppStorage(preferences))
        host.sceneBridgingOptions = [.title, .toolbars]
        let window = NSWindow(
            contentRect: CGRect(x: -9_000, y: -9_000, width: 1_280, height: 800),
            styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.toolbarStyle = .expanded
        window.contentViewController = host
        window.setContentSize(CGSize(width: 1_280, height: 800))
        window.orderBack(nil)
        return window
    }

    private static func settle(_ window: NSWindow) async throws {
        try await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()
    }

    private static func size(_ window: NSWindow, to size: CGSize) async throws {
        window.setFrame(CGRect(origin: CGPoint(x: -9_000, y: -9_000), size: size), display: true)
        try await settle(window)
    }

    /// Every split view in the window, in the window's own coordinates.
    private static func splits(in view: NSView) -> [CGRect] {
        (view is NSSplitView ? [view.convert(view.bounds, to: nil)] : []) + view.subviews.flatMap(splits)
    }

    /// Whatever the editor shows, its window goes into the room there is and stays as it was put, its least size is one
    /// size, and what it holds ends where it ends. At its least there is the column's least below the toolbar.
    @Test func itFitsAScreenOf768PointsWhateverItShows() async throws {
        let editor = EditorModel(document: ProjectDocument(project: Project()), fileURL: nil)
        let window = try Self.window(editor)
        defer { window.close() }
        try await Self.settle(window)
        try await Self.size(window, to: Self.room)
        let (frame, least) = (window.frame, window.contentMinSize)
        #expect(frame.size == Self.room, "It does not come down to the screen: \(frame.size)")
        let toolbar = frame.height - window.contentLayoutRect.height
        try #require(toolbar > 50, "There is no toolbar, and the test shows nothing")
        #expect(least.height == EditorColumn.leastSize.height + toolbar && least.width <= Self.room.width)

        for state in EditorState.allCases {
            try state.show(in: editor)
            try await Self.settle(window)
            try #require(state.isShown(in: editor), "Not shown: \(state.rawValue)")
            #expect(window.contentMinSize == least, "Another least size with \(state.rawValue)")
            #expect(window.frame == frame, "Another window with \(state.rawValue)")
            let content = try #require(window.contentView)
            for height in [Self.room.height, 100] {
                try await Self.size(window, to: CGSize(width: Self.room.width, height: height))
                #expect(window.frame.height == max(height, least.height), "\(state.rawValue)")
                let whole = content.convert(content.bounds, to: nil)
                let splits = Self.splits(in: content)
                #expect(
                    splits.count == 2 && splits.allSatisfy(whole.contains), "Out of it: \(state.rawValue) \(splits)")
            }
            #expect(window.contentLayoutRect.height == EditorColumn.leastSize.height)
            try await Self.size(window, to: Self.room)
        }
    }
}
