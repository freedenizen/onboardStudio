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
@MainActor final class FieldStage {
    private final class KeyWindow: NSWindow, NSWindowDelegate {
        var steps: UndoManager?
        override var isKeyWindow: Bool { true }
        func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { steps }
    }

    private static var isTaken = false
    private let window: KeyWindow
    /// An `NSTextField`, or the `NSTextView` of a `TextEditor`.
    private let field: NSView

    /// The keyboard is in the `index`th field of `view`.
    init(
        _ view: some View, undo: UndoManager, field index: Int = 0, size: CGSize = CGSize(width: 480, height: 480)
    ) async throws {
        while Self.isTaken { try await Task.sleep(for: .milliseconds(20)) }
        Self.isTaken = true
        var isReady = false
        defer { if !isReady { Self.isTaken = false } }
        window = KeyWindow(
            contentRect: CGRect(origin: CGPoint(x: -9_000, y: -9_000), size: size), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.steps = undo
        window.delegate = window
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: view)
        window.contentView = host
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(100))
        let fields = Self.fields(in: host)
        try #require(fields.indices.contains(index))
        field = fields[index]
        try #require(window.makeFirstResponder(field))
        try await settle()
        isReady = true
    }

    private static func fields(in view: NSView) -> [NSView] {
        let isField = (view as? NSTextField)?.isEditable ?? (view as? NSTextView)?.isEditable ?? false
        return (isField ? [view] : []) + view.subviews.flatMap(fields)
    }

    func close() {
        window.close()
        Self.isTaken = false
    }

    /// Several turns of the run loop: for SwiftUI to update, the undo managers to close their groups, and the field.
    /// Each sleep is a turn of its own, however long another test keeps the main thread.
    func settle() async throws { for _ in 0..<3 { try await Task.sleep(for: .milliseconds(10)) } }

    private var editor: NSTextView? { window.firstResponder as? NSTextView }
    var isEditing: Bool { editor != nil }
    var shows: String { (field as? NSTextField)?.stringValue ?? (field as? NSTextView)?.string ?? "" }

    /// What has the keyboard, as `UndoMenuState` finds it.
    private var undoManager: UndoManager? { window.firstResponder?.undoManager ?? window.undoManager }
    /// Edit ▸ Undo and Redo, dimmed where there is nothing to take back.
    var undoTitle: String { undoManager.map { $0.canUndo ? $0.undoMenuItemTitle : "–" } ?? "–" }
    var redoTitle: String { undoManager.map { $0.canRedo ? $0.redoMenuItemTitle : "–" } ?? "–" }

    func undo() async throws { try await send("undo:") }
    func redo() async throws { try await send("redo:") }

    /// As the Edit menu's items do.
    private func send(_ action: String) async throws {
        window.firstResponder?.tryToPerform(Selector((action)), with: nil)
        try await settle()
    }

    /// Over all that is in the field, a character at a time; nothing empties it.
    func type(_ text: String) async throws {
        let editor = try #require(editor)
        editor.selectAll(nil)
        if text.isEmpty {
            editor.insertText("", replacementRange: editor.selectedRange())
            try await settle()
        }
        for character in text {
            editor.insertText(String(character), replacementRange: editor.selectedRange())
            try await settle()
        }
    }

    func pressReturn() async throws {
        try #require(editor).insertNewline(nil)
        try await settle()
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
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: key == .escape ? [] : [.numericPad, .function],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: key.rawValue)
        window.sendEvent(try #require(event))
        try await settle()
    }

    func leave() async throws {
        window.makeFirstResponder(nil)
        try await settle()
    }
}
