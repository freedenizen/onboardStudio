import AppKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// What the table of the Attributes window lists, at whichever level it is editing (#932): the chain
/// the rows resolve through, what the file in view offers, and what the window says about both.
struct AttributeTable {
    var chain: AttributeMappingChain
    var columns = AttributeColumns()
    /// The attributes gauges on show need and have no data for, by identifier (#755).
    var waiting: [String: WaitingChannel] = [:]
    /// What the file's channels with no names call for, if anything.
    var notice: String?
    /// Lets the file on show follow the Logbook's mapping, when it is one that could (#933).
    var followLogbook: (() -> Void)?
    /// Why there are no columns to choose from, when there should be.
    var problem: Problem?
    /// What this level does, and which file the automatic values are read from.
    var explanation = ""

    /// What keeps the file's columns from being listed.
    enum Problem: Equatable {
        case reading(String)
        case missing(String)
        case unreadable(String)

        var text: String {
            switch self {
            case .reading(let name): "Reading \(name)…"
            case .missing(let name):
                "The file of \(name) is not where it was, so its columns are not listed. A column’s name can "
                    + "still be typed."
            case .unreadable(let name):
                "The file of \(name) could not be read, so its columns are not listed. A column’s name can "
                    + "still be typed."
            }
        }
    }
}

/// Moving a row up a level, as a row's menu offers it (#932).
struct AttributeRowMove: Identifiable {
    enum Target: Hashable {
        case car, allSessions

        var title: String { self == .car ? "Move to This Car" : "Move to All Sessions" }
    }

    var target: Target
    /// Not offered, because the car sets some of it itself and that would be in force here instead.
    var isHeldByCar: Bool
    var id: Target { target }

    static let heldByCar = "This Car Maps It Differently"
}

/// What the row with the keyboard can have done to it, for the Edit menu.
struct AttributeRowActions {
    var moves: [AttributeRowMove]
    var canClear: Bool
    var move: (AttributeRowMove.Target) -> Void
    var clear: () -> Void
}

/// The items of a row's menu, of its right-click menu and of Edit ▸ Attribute Row.
struct AttributeRowMenuItems: View {
    let actions: AttributeRowActions

    var body: some View {
        ForEach(actions.moves) { move in
            Button(move.target.title) { actions.move(move.target) }
                .disabled(move.isHeldByCar)
            // A dimmed item says nothing of why, and a menu shows no help tag.
            if move.isHeldByCar { Text(AttributeRowMove.heldByCar) }
        }
        if !actions.moves.isEmpty { Divider() }
        Button("Clear Mapping", action: actions.clear)
            .disabled(!actions.canClear)
    }
}

extension FocusedValues {
    /// What can be done to the row of the Attributes window that has the keyboard.
    @Entry var attributeRow: AttributeRowActions?
}

/// Which of the window's fields, *From* or *on at or above*, hold typing not yet written, and the window
/// they are in (#932).
///
/// A field writes on Return or when the keyboard leaves it, to the level the window is on at that
/// moment. So the level is changed only after what was typed has gone where it was typed for; and ⌘Z
/// takes back typing while there is some, and the last change to the mapping otherwise.
@MainActor final class AttributeTyping {
    weak var window: NSWindow?
    private var fields: Set<AttributeFocus> = []

    func set(_ field: AttributeFocus, isTyping: Bool) {
        if isTyping { fields.insert(field) } else { fields.remove(field) }
    }

    /// Whether ⌘Z belongs to the text field with the keyboard: a row's, half typed, or the filter.
    var hasTyping: Bool {
        !fields.isEmpty || (window?.firstResponder as? NSTextView)?.delegate is NSSearchField
    }

    /// Does `body` once what was typed has been written: at once when nothing was.
    func settle(then body: @escaping @MainActor () -> Void) {
        guard !fields.isEmpty else { return body() }
        window?.makeFirstResponder(nil)
        Task { @MainActor in
            for _ in 0..<20 where !fields.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
            body()
        }
    }
}
