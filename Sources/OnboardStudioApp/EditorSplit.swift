import SwiftUI

/// The editor's window below its toolbar: the sidebar, the column with the preview and the timeline, and the inspector.
///
/// Its least height is said here and nowhere inside. Each pane of a split view adds the height of the window's toolbar to
/// the least height of what it holds, and the window adds it once more: with one split view in another it was counted
/// three times, and the smallest window was taller than a 768-point screen has room for (#935). A frame with a least and
/// a greatest height answers for itself and not for what it holds. A pane is as tall as the window whatever it says.
struct EditorSplit: View {
    let editor: EditorModel

    var body: some View {
        // A plain split view holds the inspector: SwiftUI's `.inspector` adds twice its ideal width to
        // the window's minimum, which kept the window from fitting 1024-point displays.
        HSplitView {
            NavigationSplitView {
                SidebarView(editor: editor)
                    .navigationSplitViewColumnWidth(min: 180, ideal: 240)
            } detail: {
                EditorColumn(editor: editor)
            }
            .frame(minWidth: 700)
            .layoutPriority(1)
            if editor.showInspector {
                InspectorView(editor: editor)
                    .frame(minWidth: 280, idealWidth: 300, maxWidth: 460)
            }
        }
        .frame(minHeight: EditorColumn.leastSize.height, maxHeight: .infinity)
    }
}

/// The preview with what stands above and below it.
///
/// Its least size is one size, whatever it shows. A split view takes the least size of what it holds in the window's
/// own constraint pass, and asks for another pass when it is a new one. On macOS 27 a step of it there can go round
/// without an end, and AppKit then stops the app: a row that came with each file read did it (#877), a status line whose
/// height followed its wrapping (#894), and a split that added the segment lane and the status line at once (#935). So
/// the rows that come and go take their height from the preview and the timeline, within a size that has room for all.
/// For the manual sync panel, which only opens when it is asked for, the preview's own least is less (`PreviewView`).
/// To the split view it tells its least width alone: the least height is `EditorSplit`'s to say.
struct EditorColumn: View {
    /// Room for the content at its least with every row that comes and goes: `EditorColumnTests` holds it to that.
    static let leastSize = CGSize(width: 480, height: 560)

    let editor: EditorModel

    var body: some View {
        EditorColumnContent(editor: editor)
            .frame(
                minWidth: Self.leastSize.width, maxWidth: .infinity,
                minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

struct EditorColumnContent: View {
    let editor: EditorModel

    var body: some View {
        RowsByPriority {
            VStack(spacing: 0) {
                if editor.pictureTool != nil {
                    PictureToolBar(editor: editor)
                    Divider()
                } else {
                    BarAbovePreview(editor: editor)
                }
            }
            .layoutPriority(2)
            PreviewView(editor: editor)
                .layoutPriority(-1)
            Divider()
            // Under the preview, not over it: manual sync is judged by looking at the
            // picture while nudging, which a sheet made impossible.
            if editor.showSyncWizard {
                SyncPanelView(editor: editor)
                Divider()
            }
            TransportView(editor: editor)
            // First pick of the room after the fixed bars, so a second and third data
            // file each get a lane (#868); the preview's minimum is kept back from it.
            TimelineView(editor: editor)
                .layoutPriority(3)
                // Over the foot of the timeline, where the file's own lane is, rather than a
                // row of its own: a row that came and went with every read changed the
                // column's least height, and on CI's screen the window then left the
                // screen and AppKit stopped the app (#877). An overlay takes no height.
                .overlay(alignment: .bottom) {
                    if !editor.dataFilesBeingRead.isEmpty {
                        DataReadingLine(names: editor.dataFilesBeingRead)
                    }
                }
            StatusLineView(editor: editor)
                .layoutPriority(1)
        }
    }
}

/// Rows from top to bottom, which take their height in the order of their priorities: each is offered what is there
/// with the least of all those after it kept back. The timeline is first, then the bar, the status line and the fixed
/// rows, and the preview has the rest.
///
/// A `VStack` keeps back less than that. In a low window the bar and the status line took lines there was no room for,
/// and what was at the foot, the lanes and the status line itself, went out of the window (#935).
struct RowsByPriority: Layout {
    /// A column, as a stack says of itself: what a `Divider` or a `Spacer` that is a row goes by.
    static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        properties.stackOrientation = .vertical
        return properties
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = Self.sizes(proposal, subviews)
        return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (row, size) in zip(subviews, Self.sizes(ProposedViewSize(bounds.size), subviews)) {
            row.place(
                at: CGPoint(x: bounds.midX, y: y), anchor: .top,
                proposal: ProposedViewSize(width: bounds.width, height: size.height))
            y += size.height
        }
    }

    private static func sizes(_ proposal: ProposedViewSize, _ rows: Subviews) -> [CGSize] {
        guard let height = proposal.height else { return rows.map { $0.sizeThatFits(proposal) } }
        func size(_ index: Int, _ height: CGFloat) -> CGSize {
            rows[index].sizeThatFits(ProposedViewSize(width: proposal.width, height: height))
        }
        var sizes = rows.indices.map { size($0, 0) }
        var left = height
        var later = rows.indices.sorted { (rows[$0].priority, $1) > (rows[$1].priority, $0) }
        while !later.isEmpty {
            let index = later.removeFirst()
            let room = left - later.map { sizes[$0].height }.reduce(0, +)
            // Not `max`: of no number and nothing it is no number.
            sizes[index] = size(index, room > 0 ? room : 0)
            // Without an end, as a window asks for its greatest size, there is as much left for the next row, whatever
            // this one took: less an endless row it would be no number, and be offered to every row after it.
            if left.isFinite { left -= sizes[index].height }
        }
        return sizes
    }
}
