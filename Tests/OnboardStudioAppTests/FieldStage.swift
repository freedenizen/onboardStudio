import AppKit
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// What the fields under test show, with an undo manager as the document's is: every change is a step with a name.
@MainActor @Observable final class Stepped<Value: Equatable & Sendable> {
    private(set) var value: Value
    /// The names of the edits made, what was undone and redone left out.
    @ObservationIgnored private(set) var edits: [String] = []
    @ObservationIgnored let undo: UndoManager

    init(_ value: Value) {
        self.value = value
        undo = UndoManager()
    }

    func edit(_ name: String, _ change: (inout Value) -> Void) {
        var new = value
        change(&new)
        guard new != value else { return }
        edits.append(name)
        set(new, name)
    }

    private func set(_ new: Value, _ name: String) {
        let old = value
        undo.registerUndo(withTarget: self) { stepped in MainActor.assumeIsolated { stepped.set(old, name) } }
        undo.setActionName(name)
        value = new
    }
}

/// A window nobody sees that holds a view's real text fields, with the keyboard in one of them.
///
/// One at a time, whatever suites run together: the keyboard leaves the field of one window for that of the next. Close
/// it for the next to begin.
///
/// The app's own event loop runs meanwhile. Without it AppKit closes a group of undo steps with the turn of the run
/// loop; an app closes it with its next event, and until then it is open (#1052).
///
/// And the app says that this is its key window. While it had none, AppKit took typing back in a field and told nobody,
/// so SwiftUI kept what had been taken back: a fault these tests found and no driver has met (#1056).
///
/// It is not the app all the same: this process is never active, nothing is on screen, keys go to the field's editor
/// and not through the app, and Undo is sent to the window's first responder and not chosen from the menu. A fault
/// found here is one of the app once a UI test, or somebody at a Mac, has seen it there.
@MainActor final class FieldStage {
    private final class KeyWindow: NSWindow, NSWindowDelegate {
        var steps: UndoManager?
        override var isKeyWindow: Bool { true }
        func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { steps }
    }

    private static var isTaken = false
    /// The window with the keyboard, as `NSApp.keyWindow` has it.
    private static weak var keyWindow: NSWindow?
    /// Has `NSApp.keyWindow` answer with the stage's window while there is one: macOS makes none key for a process that is
    /// not active, and to be active would take the keyboard from whoever is at the Mac.
    private static let hasKeyWindow: Bool = {
        typealias Getter = @convention(c) (NSApplication, Selector) -> NSWindow?
        let getter = #selector(getter: NSApplication.keyWindow)
        guard let method = class_getInstanceMethod(NSApplication.self, getter) else { return false }
        let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        let staged: @convention(block) (NSApplication) -> NSWindow? = { app in
            guard Thread.isMainThread else { return original(app, getter) }
            return MainActor.assumeIsolated { keyWindow } ?? original(app, getter)
        }
        method_setImplementation(method, imp_implementationWithBlock(staged))
        return true
    }()
    private let window: KeyWindow
    let field: NSTextField

    /// The keyboard is in the `index`th field of `view`.
    init(
        _ view: some View, undo: UndoManager, field index: Int = 0, size: CGSize = CGSize(width: 480, height: 480)
    ) async throws {
        while Self.isTaken { try await Task.sleep(for: .milliseconds(20)) }
        Self.isTaken = true
        var isReady = false
        defer { if !isReady { Self.leave() } }
        // From the run loop: from a task, which is on the main queue, nothing else of that queue would run in it.
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                NSApplication.shared.run()
                // Not when it is told to stop: it says at once that it is not running, and goes on until it has handled
                // an event. The next stage's run would be inside this one.
                Self.isTaken = false
            }
        }
        while !NSApplication.shared.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        window = KeyWindow(
            contentRect: CGRect(origin: CGPoint(x: -9_000, y: -9_000), size: size), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.steps = undo
        window.delegate = window
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: view)
        window.contentView = host
        try #require(Self.hasKeyWindow)
        Self.keyWindow = window
        window.orderBack(nil)
        field = try await Self.field(index, in: host)
        try #require(window.makeFirstResponder(field))
        try await settle()
        isReady = true
    }

    /// The `index`th field of `host`, once SwiftUI has made it: it does so as it lays the view out.
    private static func field(_ index: Int, in host: NSView) async throws -> NSTextField {
        let limit = ContinuousClock.now + .seconds(20)
        while true {
            host.layoutSubtreeIfNeeded()
            let fields = fields(in: host)
            if fields.indices.contains(index) { return fields[index] }
            try #require(.now < limit, "\(fields.count) fields in the view after 20 s, and none at \(index)")
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private static func fields(in view: NSView) -> [NSTextField] {
        ((view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []) + view.subviews.flatMap(fields)
    }

    func close() {
        window.close()
        Self.leave()
    }

    private static func leave() {
        keyWindow = nil
        NSApp.stop(nil)
        // It stops once it has handled an event.
        NSApp.postEmptyEvent()
    }

    /// What a step may change, a turn or more after it.
    private struct State: Equatable {
        var shows, undoTitle, redoTitle: String
        var isEditing: Bool
        var openGroups: Int?
    }
    private var state: State {
        State(
            shows: shows, undoTitle: undoTitle, redoTitle: redoTitle, isEditing: isEditing,
            openGroups: editor?.undoManager?.groupingLevel)
    }

    /// Turns of the run loop until three in a row change nothing: for SwiftUI to update, the undo managers to close
    /// their groups, and the field. Each sleep is a turn of its own, however long another test keeps the main thread.
    /// SwiftUI is asked to update in each: when it does so by itself is its own affair (#1060).
    func settle() async throws {
        var (last, quiet) = (state, 0)
        for _ in 0..<200 where quiet < 3 {
            try await Task.sleep(for: .milliseconds(10))
            window.contentView?.layoutSubtreeIfNeeded()
            let now = state
            quiet = now == last ? quiet + 1 : 0
            last = now
        }
    }

    /// Does what a key or a click does between two events, it going down and it going up: the app closes the groups of undo
    /// steps with each. A change nobody at the keyboard makes comes with none, so there are none in `settle`.
    private func strike(_ act: () -> Void) async throws {
        NSApp.postEmptyEvent()
        try await settle()
        act()
        try await settle()
        NSApp.postEmptyEvent()
        try await settle()
    }

    private var editor: NSTextView? { window.firstResponder as? NSTextView }
    var isEditing: Bool { editor != nil }
    var shows: String { field.stringValue }

    /// Edit ▸ Undo and Redo as the menu has them, dimmed where there is nothing to take back.
    var undoTitle: String { UndoMenuState.shared.canUndo ? UndoMenuState.shared.undoTitle : "–" }
    var redoTitle: String { UndoMenuState.shared.canRedo ? UndoMenuState.shared.redoTitle : "–" }

    func undo() async throws { try await send("undo:") }
    func redo() async throws { try await send("redo:") }

    /// As the Edit menu's items do.
    private func send(_ action: String) async throws {
        try await strike { window.firstResponder?.tryToPerform(Selector((action)), with: nil) }
    }

    /// Over all that is in the field, a character at a time; nothing empties it.
    func type(_ text: String) async throws {
        let editor = try #require(editor)
        editor.selectAll(nil)
        if text.isEmpty {
            try await strike { editor.insertText("", replacementRange: editor.selectedRange()) }
        }
        for character in text {
            try await strike { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
        }
    }

    func pressReturn() async throws {
        let editor = try #require(editor)
        try await strike { editor.insertNewline(nil) }
    }

    enum Key: UInt16 {
        case escape = 53
        case down = 125
        case up = 126
    }

    func press(_ key: Key) async throws {
        let character =
            switch key {
            case .escape: "\u{1B}"
            case .down: "\u{F701}"
            case .up: "\u{F700}"
            }
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: key == .escape ? [] : [.numericPad, .function],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false,
                keyCode: key.rawValue))
        // Not through the app, which hands a key to its key window: this one is not, whatever it says.
        try await strike { window.sendEvent(event) }
    }

    func leave() async throws {
        try await strike { window.makeFirstResponder(nil) }
    }
}
