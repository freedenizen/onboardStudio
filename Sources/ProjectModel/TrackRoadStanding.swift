import Foundation
import TelemetryKit

/// Whether a Track Map can draw its track as a road (#918), and what its inspector says of it: a switch that
/// cannot be used says why, and what to do about it.
public enum TrackRoadStanding: Equatable, Sendable {
    /// The map has no data file, or one that has not been read.
    case noData
    /// The file is timed in runs over a course laid out at a venue, which has no edges of its own.
    case runs
    case noCircuit
    /// The project has no edges for the circuit, called `circuit`.
    case noEdges(circuit: String)
    case noLap
    /// There are edges, and none is beside the laps: another circuit's, or another configuration's.
    case elsewhere
    /// Road along `share` of the lap, 0 to 1, some of it between edges the measuring was not sure of.
    case road(share: Double, isPartUncertain: Bool)

    /// How the file stands before anything is laid out: `nil` when only laying the road tells.
    public init?(session: TelemetrySession?, settings: DataInputSettings?, circuit: String?) {
        guard let session, let settings else {
            self = .noData
            return
        }
        if settings.timesRuns {
            self = .runs
        } else if settings.trackEdges == nil {
            self = circuit.map(Self.noEdges(circuit:)) ?? .noCircuit
        } else if Sectors.referenceLap(in: session) == nil {
            self = .noLap
        } else {
            return nil
        }
    }

    /// How it stands once the road was laid, or could not be.
    public init(_ road: TrackRoad?) {
        self = road.map { .road(share: $0.share, isPartUncertain: $0.isPartUncertain) } ?? .elsewhere
    }

    /// Whether the switch does anything.
    public var isRoad: Bool {
        if case .road = self { return true }
        return false
    }

    /// The line under the switch.
    public var text: String {
        switch self {
        case .noData: "The road is drawn from the laps and the circuit of a data file, and this map has none to read."
        case .runs:
            "This file is timed in runs over a course of its own, and only a circuit's edges are measured, so the "
                + "map draws its line."
        case .noCircuit:
            "The road is drawn between the circuit's measured edges, and no circuit is set for this data file. "
                + "Set it in the data file's Track section."
        case .noEdges(let circuit):
            "There are no track edges for \(circuit) yet. The Logbook measures them from the circuit's aerial "
                + "photo: select the circuit there and click Track Edges…"
        case .noLap:
            "The road is laid along a complete lap, and this file has none yet. Set its start/finish on the data "
                + "file."
        case .elsewhere:
            "The track edges in this video are not beside this file's laps, so the map draws its line. Check the "
                + "circuit and its configuration on the data file."
        case .road(let share, let isPartUncertain):
            Self.text(share: share, isPartUncertain: isPartUncertain)
        }
    }

    private static func text(share: Double, isPartUncertain: Bool) -> String {
        var text =
            "The tarmac between the circuit's measured edges, in place of the line. The Line colour, or the "
            + "sectors', is its edges'."
        if share < 1 {
            // Never "100%" of a road with a gap in it.
            let percent = min(99, max(1, Int((share * 100).rounded())))
            text += " Both edges are known along \(percent)% of the lap; the rest stays a line."
        }
        if isPartUncertain {
            text += " Some stretches were measured without being sure: Track Edges… in the Logbook shows which."
        }
        return text
    }
}

/// What a project is offered when the track edges it has are not the ones kept for its circuit (#918). They
/// are never changed without asking, as that would change a video already made, but for a file that follows its
/// session's laps: it takes the circuit's edges with them (#934), and is offered nothing.
public struct CircuitEdgesOffer: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        /// The circuit has edges and the project none.
        case new
        /// Measured again or put right since the project's were copied.
        case changed
        /// The project has a copy and nothing is kept for the circuit: taken away, or never on this Mac.
        case gone
    }

    public var circuit: String
    public var change: Change

    /// `nil` when there is nothing to offer. `definition` is what the track library keeps for the circuit.
    public init?(circuit: String, settings: DataInputSettings, definition: TrackDefinition?) {
        guard !settings.timesRuns, settings.edgesDiffer(from: definition) else { return nil }
        self.circuit = circuit
        change = settings.trackEdges == nil ? .new : definition?.edges == nil ? .gone : .changed
    }

    public var text: String {
        switch change {
        case .new: "The Logbook has track edges for \(circuit) that this video does not use yet."
        case .changed: "The track edges for \(circuit) have changed in the Logbook since this video copied them."
        case .gone:
            "The Logbook has no track edges for \(circuit). This video draws its road from a copy of its own."
        }
    }

    /// The button's title, and the name of its step of Undo.
    public var action: String {
        change == .gone ? "Remove This Video's Edges" : "Use the Circuit's Edges"
    }
}
