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
        let rest = [
            edges.stretchesToCheck == 0 ? nil : count(edges.stretchesToCheck),
            edges.isPartUnmeasured ? "part of the edges not measured" : nil,
        ].compactMap(\.self)
        return ([beginning] + (rest.isEmpty ? [] : [rest.joined(separator: ", and ")])).joined(separator: "; ") + "."
    }

    /// "3 stretches to check": what Track Edges… says of `edges`, the same as the card will.
    ///
    /// A part with no edge is said and not counted: drawing some of it leaves two shorter ones, and nobody who
    /// has just put an edge right should see a number go up.
    public static func toCheck(_ edges: TrackEdges?) -> String {
        guard let edges else { return "Edges not measured" }
        switch (edges.stretchesToCheck, edges.isPartUnmeasured) {
        case (0, false): return "Nothing to check"
        case (0, true): return "Part of the edges not measured"
        case (let stretches, false): return count(stretches)
        case (let stretches, true): return "\(count(stretches)), and part of the edges not measured"
        }
    }

    private static func count(_ stretches: Int) -> String {
        stretches == 1 ? "1 stretch to check" : "\(stretches) stretches to check"
    }
}

extension TrackEdges {
    /// The stretches the measuring was unsure of.
    public var stretchesToCheck: Int { uncertain.count }

    /// Whether there are parts of the circuit where an edge is not known, which Replay estimates.
    public var isPartUnmeasured: Bool {
        // A course is a loop when either edge comes back to where it began, as a lap's line is one
        // (`EdgeLine`); on one from a place to another nothing is missing between its ends.
        let steps = [left, right].map(Self.steps(along:))
        let isLoop = steps.contains { ($0.last ?? .infinity) <= Self.longestStep }
        return steps.contains { side in
            side.isEmpty || (isLoop ? side[...] : side.dropLast()).contains { $0 > Self.longestStep }
        }
    }

    /// Metres from each point to the next, the last to the first at the end.
    private static func steps(along side: [GeoPoint]) -> [Double] {
        guard let first = side.first else { return [] }
        let plane = TrackModel.Plane(latitude0: first.latitude, longitude0: first.longitude)
        let points = side.map { plane.point(latitude: $0.latitude, longitude: $0.longitude) }
        return zip(points, points.dropFirst() + points.prefix(1)).map { here, next in
            let step = next - here
            return (step * step).sum().squareRoot()
        }
    }
}
