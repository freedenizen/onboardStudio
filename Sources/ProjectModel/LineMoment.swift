import Foundation
import TelemetryKit

extension LapLineSpec {
    /// The line as the detectors want it.
    public var finishLine: FinishLine {
        FinishLine(
            latitude: latitude, longitude: longitude, headingDegrees: headingDegrees,
            halfWidthMeters: halfWidthMeters, headingToleranceDegrees: headingToleranceDegrees)
    }
}

/// When the car is at a line (#934): the moment whose picture stands beside the line while it is placed.
public enum LineMoment {
    /// Passes this much further from the line's middle than the nearest are about as near: a car is not on the same
    /// side of a track every lap, nor is its position known to a metre.
    static let sameMeters = 15.0
    /// A crossing this long before or after the stretch looked at is still its own: moved a metre forward, the line a
    /// lap begins at is crossed just after the lap that was the best ends.
    static let margin = 1.0

    /// When the car crosses `line` in `range`, worked out between two samples: at 10 Hz they are 4 metres apart at
    /// 150 km/h. A pass counts as a crossing does, on the line's heading and within its width. The best lap begins and
    /// ends at the line, and with no laps the same place comes by once a lap; so of the passes about as near to the
    /// line's middle as the nearest it is the one closest to `last`, the moment shown before, and the first when there
    /// is none. `nil` where the car does not come to the line.
    public static func time(
        at line: LapLineSpec, in session: TelemetrySession, range: ClosedRange<Double>, last: Double?
    ) -> Double? {
        guard let latitude = session[.latitude], let longitude = session[.longitude] else { return nil }
        let wide = range.lowerBound - margin...range.upperBound + margin
        let passes = LapDetector.crossings(latitude: latitude, longitude: longitude, line: line.finishLine, in: wide)
            .filter { wide.contains($0.time) }
        guard let nearest = passes.map({ abs($0.offsetMeters) }).min() else { return nil }
        let near = passes.filter { abs($0.offsetMeters) <= nearest + sameMeters }.map(\.time)
        guard let last else { return near.first }
        return near.min { abs($0 - last) < abs($1 - last) }
    }
}

/// The place whose picture **Start/Finish and Sectors…** shows (#934).
public enum PicturedPlace: Hashable, Sendable {
    /// Where the Position slider has the dot.
    case dot
    case mark(StartFinishEditor.Selection)
}

/// The dot, the line and the gates as they are, to know which of them was touched last.
public struct SheetMarks: Equatable, Sendable {
    public var position: Double
    public var line: LapLineSpec?
    /// The finish of runs, `line` being the start.
    public var finish: LapLineSpec?
    public var gates: [LapLineSpec]
    public var selected: StartFinishEditor.Selection

    public init(
        position: Double, line: LapLineSpec? = nil, finish: LapLineSpec? = nil, gates: [LapLineSpec] = [],
        selected: StartFinishEditor.Selection = .line
    ) {
        (self.position, self.line, self.finish, self.gates, self.selected) = (position, line, finish, gates, selected)
    }

    /// The place touched since `old`, when `shown` was: the dot that was moved, else the mark that was placed, moved,
    /// put back or chosen. Gates that come and go all at once, with how a lap is divided, are not touched by that.
    public func place(since old: SheetMarks, showing shown: PicturedPlace) -> PicturedPlace {
        if position != old.position { return .dot }
        if line != old.line, line != nil { return .mark(.line) }
        if finish != old.finish, finish != nil { return .mark(.finish) }
        if gates.count == old.gates.count || gates.count == old.gates.count + 1,
            let index = gates.indices.first(where: { !old.gates.indices.contains($0) || old.gates[$0] != gates[$0] })
        {
            return .mark(.gate(index))
        }
        if gates.count < old.gates.count {
            // Those after a gate that is gone have moved up in the list.
            guard case .mark(.gate) = shown else { return stillThere(shown) }
            return stillThere(.mark(selected))
        }
        return stillThere(selected == old.selected ? shown : .mark(selected))
    }

    private func stillThere(_ place: PicturedPlace) -> PicturedPlace {
        switch place {
        case .dot: .dot
        case .mark(.line): line == nil ? .dot : place
        case .mark(.finish): finish == nil ? .dot : place
        case .mark(.gate(let index)): gates.indices.contains(index) ? place : .dot
        }
    }
}
