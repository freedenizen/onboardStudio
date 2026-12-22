import Foundation
import TelemetryKit

/// What Track Edges… says of a place on an edge, on the map and to VoiceOver (#918).
extension TrackEdgeEditor {
    /// "Left edge, 412 m into the lap: 6.25 m from the line, to check".
    public func words(for spot: Spot, in unit: TelemetryUnit = .meters) -> String {
        let side = spot.side == .left ? "Left edge" : "Right edge"
        let state =
            switch standing(at: spot) {
            case .known: ""
            case .uncertain: ", to check"
            case .estimated: ", estimated"
            }
        // To the centimetre, or a tenth of a foot: a press of an arrow key has to show.
        let across = Self.length(offset(at: spot), in: unit, digits: unit == .feet ? 1 : 2)
        let along = Self.length(distance(of: spot.station), in: unit)
        return "\(side), \(along) into the lap: \(across) from the line\(state)"
    }

    /// "Stretch to check on the right edge, 412 m into the lap, 40 m long".
    public func words(for stretch: Stretch, in unit: TelemetryUnit = .meters) -> String {
        let what = stretch.standing == .estimated ? "not measured" : "to check"
        return "Stretch \(what) on the \(stretch.side == .left ? "left" : "right") edge, "
            + "\(Self.length(distance(of: stretch.first), in: unit)) into the lap, "
            + "\(Self.length(Double(stretch.count) * line.step, in: unit)) long"
    }

    private static func length(_ metres: Double, in unit: TelemetryUnit, digits: Int = 0) -> String {
        let shown = unit == .feet ? metres / 0.3048 : metres
        return "\(shown.formatted(.number.precision(.fractionLength(digits)))) \(unit == .feet ? "ft" : "m")"
    }
}
