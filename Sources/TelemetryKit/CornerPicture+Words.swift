import Foundation

// What is said of the road in a corner's picture (#918): where its edges come from, and how far a line can be
// believed against them.
extension CornerPicture {
    /// "measured from an aerial photo and adjusted by hand".
    static func origin(of edges: TrackEdges) -> String {
        switch (edges.source.kind, edges.adjustedByHand) {
        case (.aerialPhoto, false): "measured from an aerial photo"
        case (.aerialPhoto, true): "measured from an aerial photo and adjusted by hand"
        case (.drawn, _): "drawn by hand"
        default: "kept for this circuit"
        }
    }

    /// "1 m to 3 m": how far a GPS puts a lap from the true ground.
    private static func groundError(_ format: CoachingNotes.Formatter) -> String {
        let plain = CoachingNotes.Formatter(units: format.units)
        return "\(plain.metres(1)) to \(plain.metres(groundErrorMeters))"
    }

    /// "5 m": the same for this session, where it is worse.
    private func lineError(_ format: CoachingNotes.Formatter) -> String {
        CoachingNotes.Formatter(units: format.units).metres(lineErrorMeters)
    }

    /// The line under the picture; `nil` when it shows no road, `edges` being the circuit's.
    public func roadCaption(_ edges: TrackEdges, format: CoachingNotes.Formatter) -> String? {
        guard hasRoad else { return nil }
        let origin = "The road's edges are \(Self.origin(of: edges)); "
        return [
            origin
                + (isCoarse
                    ? "this session's GPS can put a line about \(lineError(format)) off against them."
                    : "a line can sit \(Self.groundError(format)) off against them."),
            isPartUncertain ? "Dashed where Track Edges… has one still to check." : nil,
            isPartOfTheRoadUnknown ? "None is drawn where it is not known." : nil,
        ].compactMap(\.self).joined(separator: " ")
    }

    /// The picture's help tag.
    public func help(_ edges: TrackEdges?, format: CoachingNotes.Formatter) -> String {
        if isRoadLeftOut {
            return "The two lines through the corner from GPS, this lap in the accent colour. The road is not drawn: "
                + "this session's GPS is rated Poor, too coarse to say where on it a lap ran, and the lines are to be "
                + "read only roughly."
        }
        guard hasRoad, let edges else {
            return "The two lines through the corner from GPS, this lap in the accent colour. Lap-to-lap spread is "
                + "about a metre and absolute accuracy one to three, so read the lines relative to each other."
        }
        let plain = CoachingNotes.Formatter(units: format.units)
        let lines =
            "The two lines through the corner from GPS, this lap in the accent colour, on the road between its "
            + "edges, which are \(Self.origin(of: edges)). "
        if isCoarse {
            return lines
                + "This session's GPS places the car to about \(lineError(format)), so a line can sit that far "
                + "off against the edges. Trust a difference between the two lines only where it is larger than that, "
                + "and only roughly how much road was left."
        }
        return lines + "GPS puts a lap within about \(plain.metres(1)) of another "
            + "lap of the session but \(Self.groundError(format)) from the true ground, so a line can sit that far off "
            + "against the edges. Trust the difference between the two lines, and only roughly how much road was left."
    }

    /// What VoiceOver adds to the picture's description; empty with no road.
    public func spokenRoad(_ edges: TrackEdges, format: CoachingNotes.Formatter) -> String {
        guard hasRoad else { return "" }
        let plain = CoachingNotes.Formatter(units: format.units)
        let room = room.map { room in
            switch room.place {
            case .apex: "about \(plain.metres(room.metres)) from the inside edge at the apex"
            case .exit: "about \(plain.metres(room.metres)) from the outside edge at the exit"
            }
        }
        return [
            "The road's edges are drawn behind them, \(Self.origin(of: edges)).",
            isCoarse ? "This session's GPS can put a line about \(lineError(format)) off against them." : nil,
            isPartUncertain ? "Part of them is still to be checked." : nil,
            isPartOfTheRoadUnknown ? "Part of them is not known and not drawn." : nil,
            room.isEmpty ? nil : "This lap's line was \(room.joined(separator: ", and ")).",
        ].compactMap(\.self).joined(separator: " ")
    }
}
