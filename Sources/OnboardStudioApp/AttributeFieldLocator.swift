import AppKit
import SwiftUI

/// Where each *From* field of the attribute table is, as AppKit has it, so the window can give one
/// the keyboard itself (#817).
///
/// Once a click has put the keyboard in one of the table's fields, SwiftUI takes no notice of the
/// focus state being set to another. Measured on macOS 26.7 with #817's UI test, which clicks RPM's
/// field, brings the editor forward and presses the next step's Map Attributes…: setting the focus
/// state to the gear's field, to Speed's or to Longitudinal G's left the keyboard in RPM's every
/// time, with the table's default focus or without it. `makeFirstResponder` on the gear's field
/// moved it at once, and the focus state followed — but only when it was asked alone: a focus-state
/// write in the same turn, which SwiftUI did not act on, left the keyboard back in RPM's field.
@MainActor
enum AttributeFieldLocator {
    private final class Anchor {
        weak var view: NSView?
        init(_ view: NSView) { self.view = view }
    }

    private static var anchors: [String: Anchor] = [:]

    /// Told of a view as it joins a window, and not each time SwiftUI updates it: a table made anew, as for
    /// another video, has its old rows updated once more after the new ones are made, and the old ones,
    /// in no window by then, were what was found (#932).
    static func register(_ view: NSView, as identifier: String) {
        anchors[identifier] = Anchor(view)
    }

    /// Gives the keyboard to the field `identifier` names, through AppKit. Whether the field has
    /// it: `false` when the row has not been made yet, or the window would not let it go.
    @discardableResult
    static func focus(_ identifier: String) -> Bool {
        guard let anchor = anchors[identifier]?.view, let window = anchor.window,
            let content = window.contentView
        else { return false }
        let frame = anchor.convert(anchor.bounds, to: nil)
        guard let field = editableField(in: content, containing: NSPoint(x: frame.midX, y: frame.midY)) else {
            return false
        }
        // A field being edited has handed the keyboard to the window's field editor, on its behalf.
        if (window.firstResponder as? NSTextView)?.delegate === field { return true }
        return window.makeFirstResponder(field)
    }

    private static func editableField(in view: NSView, containing point: NSPoint) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable, !field.isHiddenOrHasHiddenAncestor,
            field.convert(field.bounds, to: nil).contains(point)
        {
            return field
        }
        for subview in view.subviews {
            if let field = editableField(in: subview, containing: point) { return field }
        }
        return nil
    }
}

/// An empty view behind a *From* field that tells `AttributeFieldLocator` where the field is. It
/// takes no clicks and is not read by VoiceOver.
struct AttributeFieldAnchor: NSViewRepresentable {
    let identifier: String

    func makeNSView(context: Context) -> PassThroughView {
        let view = PassThroughView()
        view.identifierOfField = identifier
        return view
    }

    func updateNSView(_ view: PassThroughView, context: Context) {
        if view.identifierOfField != identifier { view.identifierOfField = identifier }
    }

    final class PassThroughView: NSView {
        var identifierOfField = "" {
            didSet { register() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            register()
        }

        private func register() {
            if window != nil { AttributeFieldLocator.register(self, as: identifierOfField) }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
    }
}
