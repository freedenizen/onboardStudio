import SwiftUI

/// How a map of a circuit is looked at: the whole of it fitted to the view, zoomed about one of its points.
/// Shared by Name Turns… and Track Edges….
struct MapZoom: Equatable {
    let size: CGSize
    let zoom: Double
    /// The point of the whole drawing at the middle of the view.
    let focus: CGPoint

    init(size: CGSize, zoom: Double, focus: CGPoint?) {
        self.size = size
        self.zoom = zoom
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        self.focus = zoom > 1 ? (focus ?? middle) : middle
    }

    /// Where a point of the whole drawing is now.
    func place(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - focus.x) * zoom + size.width / 2, y: (point.y - focus.y) * zoom + size.height / 2)
    }

    /// `point` of the whole drawing, kept where the zoomed map still shows the circuit.
    func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), size.width), y: min(max(point.y, 0), size.height))
    }

    /// The focus after the map, looked at like this, was dragged by `translation`.
    func panned(by translation: CGSize) -> CGPoint {
        clamped(CGPoint(x: focus.x - translation.width / zoom, y: focus.y - translation.height / zoom))
    }
}

/// Zoom Out and Zoom In, in the corner of a map.
struct MapZoomButtons: View {
    @Binding var zoom: Double
    let range: ClosedRange<Double>
    /// What zooming in is for, as its help tag.
    let help: String
    /// Before `.zoomIn` and `.zoomOut` in the buttons' identifiers.
    let identifier: String

    var body: some View {
        HStack(spacing: 2) {
            Button {
                zoom = max(zoom / 1.5, range.lowerBound)
            } label: {
                Label("Zoom Out", systemImage: "minus.magnifyingglass")
            }
            .disabled(zoom <= range.lowerBound)
            .help("Shows more of the circuit")
            .accessibilityIdentifier("\(identifier).zoomOut")
            Button {
                zoom = min(zoom * 1.5, range.upperBound)
            } label: {
                Label("Zoom In", systemImage: "plus.magnifyingglass")
            }
            .disabled(zoom >= range.upperBound)
            .help(help)
            .accessibilityIdentifier("\(identifier).zoomIn")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.accessoryBar)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }
}
