import AppKit
import SwiftUI

/// Names a split button — a `Menu` with a `primaryAction` — for VoiceOver, from behind it.
/// SwiftUI draws one as a segmented control, the button and then the arrow, and
/// `.accessibilityLabel` on the `Menu` never reaches that control: it read as a pop-up button
/// with no name, holding a button that had one (#791). This names the control itself.
///
/// The arrow stays unnamed: SwiftUI gives its segment neither a label nor an image, and AppKit
/// has no way to name a segment otherwise.
struct SplitButtonName: NSViewRepresentable {
    let name: String

    init(_ name: String) { self.name = name }

    func makeNSView(context: Context) -> NamingView {
        let view = NamingView()
        view.name = name
        return view
    }

    func updateNSView(_ view: NamingView, context: Context) {
        view.name = name
        view.apply()
    }

    final class NamingView: NSView {
        var name = ""

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            // SwiftUI may put the control in place after this view.
            Task { @MainActor [weak self] in self?.apply() }
        }

        override func layout() {
            super.layout()
            apply()
        }

        func apply() {
            guard let control = control(), control.accessibilityLabel() != name else { return }
            control.setAccessibilityLabel(name)
        }

        /// The segmented control this view lies behind: the innermost one under its centre.
        private func control() -> NSSegmentedControl? {
            guard let content = window?.contentView else { return nil }
            let mine = convert(bounds, to: nil)
            let centre = NSPoint(x: mine.midX, y: mine.midY)
            func search(_ view: NSView) -> NSSegmentedControl? {
                guard view.convert(view.bounds, to: nil).contains(centre) else { return nil }
                if let control = view as? NSSegmentedControl { return control }
                for subview in view.subviews.reversed() {
                    if let found = search(subview) { return found }
                }
                return nil
            }
            return search(content)
        }
    }
}
