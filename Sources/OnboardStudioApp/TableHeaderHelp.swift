import AppKit
import SwiftUI

/// Help tags on the headings of the table it lies behind, by column title. SwiftUI's
/// `TableColumn` takes only text for its heading, and a help tag given to that text never reaches
/// the header, so this sets `NSTableColumn.headerToolTip` on the `NSTableView` SwiftUI builds.
///
/// The Logbook's **PB** column: hovering a star said what it was, the heading said nothing (#791).
struct TableHeaderHelp: NSViewRepresentable {
    /// A column's title and the help tag for its heading.
    let tags: [String: String]

    func makeNSView(context: Context) -> HelpView {
        let view = HelpView()
        view.tags = tags
        return view
    }

    func updateNSView(_ view: HelpView, context: Context) {
        view.tags = tags
        view.apply()
    }

    final class HelpView: NSView {
        var tags: [String: String] = [:]

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            // SwiftUI may add the columns after this view reaches the window.
            Task { @MainActor [weak self] in self?.apply() }
        }

        override func layout() {
            super.layout()
            apply()
        }

        /// Again whenever SwiftUI updates the table: it may have made its columns anew.
        func apply() {
            guard let table = table() else { return }
            for column in table.tableColumns {
                let tag = tags[column.title]
                if column.headerToolTip != tag { column.headerToolTip = tag }
            }
        }

        /// The table this view lies behind: the first, going outwards, whose scroll view covers it.
        private func table() -> NSTableView? {
            guard window != nil else { return nil }
            let mine = convert(bounds, to: nil)
            let centre = NSPoint(x: mine.midX, y: mine.midY)
            var ancestor = superview
            while let container = ancestor {
                if let table = Self.tables(in: container).first(where: { table in
                    let shown: NSView = table.enclosingScrollView ?? table
                    return shown.convert(shown.bounds, to: nil).contains(centre)
                }) {
                    return table
                }
                ancestor = container.superview
            }
            return nil
        }

        private static func tables(in view: NSView) -> [NSTableView] {
            if let table = view as? NSTableView { return [table] }
            return view.subviews.flatMap { tables(in: $0) }
        }
    }
}

extension TableHeaderHelp {
    /// The Logbook's sessions: the stars explain themselves under the pointer, and the heading
    /// explains the column (#791).
    static let logbookSessions = TableHeaderHelp(tags: [
        "PB": "Filled star: the personal best at its circuit now, overall or in its car. "
            + "Hollow star: a personal best when it was driven, since beaten. No star: neither."
    ])
}
