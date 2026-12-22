import Foundation
import TelemetryKit

/// What a circuit's card in the Logbook says of its edges (#918): where they come from, and how many
/// stretches somebody should look at. They are measured with nobody asking, so without a line on the card
/// nothing would say that they were, nor that a few places are worth a look in Track Edges….
public enum CircuitEdgesLine {
    /// "Track edges measured from the aerial photo; 3 stretches to check."; `nil` for none.
    public static func make(_ edges: TrackEdges?) -> String? {
        guard let edges else { return nil }
        let beginning =
            switch (edges.source.kind, edges.adjustedByHand) {
            case (.aerialPhoto, false): "Track edges measured from the aerial photo"
            case (.aerialPhoto, true): "Track edges measured from the aerial photo and adjusted by hand"
            case (.drawn, _): "Track edges drawn by hand"
            default: "Track edges kept for this circuit"
            }
        return edges.stretchesToCheck == 0
            ? "\(beginning)." : "\(beginning); \(count(edges.stretchesToCheck).lowercased())."
    }

    /// "3 stretches to check", "Nothing to check": also what Track Edges… says of itself.
    public static func count(_ stretches: Int) -> String {
        switch stretches {
        case 0: "Nothing to check"
        case 1: "1 stretch to check"
        default: "\(stretches) stretches to check"
        }
    }
}

extension TrackEdges {
    /// The stretches the measuring was unsure of, and the gaps where an edge is not known.
    public var stretchesToCheck: Int {
        uncertain.count + gaps(in: left) + gaps(in: right)
    }

    private func gaps(in side: [GeoPoint]) -> Int {
        guard let first = side.first else { return 1 }
        let plane = TrackModel.Plane(latitude0: first.latitude, longitude0: first.longitude)
        let points = side.map { plane.point(latitude: $0.latitude, longitude: $0.longitude) }
        return zip(points, points.dropFirst() + points.prefix(1)).filter { here, next in
            let step = next - here
            return (step * step).sum().squareRoot() > Self.longestStep
        }.count
    }
}
