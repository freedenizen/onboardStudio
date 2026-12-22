import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The road behind the lines of every corner in Coaching (#918): Replay's, for the session being read, at the
/// real edges its circuit has. Built once for the session and not for a corner.
struct CoachingRoad: Sendable {
    let place: Place
    let model: TrackModel
    let edges: TrackEdges
    /// How far the session's positions can be trusted against them; `nil` when not judged.
    let gps: GPSQuality?

    /// What a road is of: a session, read as it is now, and the circuit it is at.
    nonisolated struct Place: Hashable, Sendable {
        var source: String
        var input: InputID
        /// Changes when the laps are cut elsewhere, which the road's distances are along (`lapsFingerprint`).
        var sessionStamp: Int
        var definitionKey: String
        var bestLapNumber: Int?
    }

    /// When to look at the circuit's edges again: for another choice, which can be of a session elsewhere, and
    /// when any track definition has changed. Finding the place itself is too much work for each redraw.
    struct Request: Hashable {
        var selection: CoachingSelection
        /// Where the Logbook has a session of its own; a project's data file says so itself.
        var logbookKey: String?
        var definitionChanges: Int
    }
}

extension CoachingSource {
    /// What the session's circuit and configuration are kept under in the track library, as Replay finds them;
    /// empty at no known circuit.
    func definitionKey(for session: TelemetrySession) -> String {
        input.flatMap { editor?.trackKey(for: $0.id) } ?? circuitKey(for: session)
    }

    /// The lap Replay draws the road along.
    func bestLapNumber(of session: TelemetrySession) -> Int? {
        (self as? LogbookCoachingSource)?.entry.bestLapNumber
            ?? BestLapMarks.bestLapNumber(of: session, lapMarks: lapMarks)
    }
}

/// Keeps the road in step with what Coaching is reading, and with the circuit's edges when they are measured or put
/// right while it is open.
struct CoachingRoadReading: ViewModifier {
    let source: any CoachingSource
    let selection: CoachingSelection
    let session: TelemetrySession
    @Binding var road: CoachingRoad?
    /// Steps when a track definition is saved or removed, wherever that was.
    @State private var definitionChanges = 0

    func body(content: Content) -> some View {
        content
            .task(id: request) { await read() }
            .onReceive(
                NotificationCenter.default.publisher(for: .trackDefinitionsChanged).receive(on: DispatchQueue.main)
            ) { _ in definitionChanges += 1 }
    }

    private var request: CoachingRoad.Request {
        CoachingRoad.Request(
            selection: selection,
            logbookKey: (source as? LogbookCoachingSource).map { LogbookFilter.circuitKey(of: $0.entry) },
            definitionChanges: definitionChanges)
    }

    /// Reads the circuit's edges and builds the road at them, unless they are the ones it has. With none there
    /// is no road: an estimated one beside the lines would mislead.
    private func read() async {
        let place = CoachingRoad.Place(
            source: source.id, input: selection.input.id, sessionStamp: selection.sessionStamp,
            definitionKey: source.definitionKey(for: session), bestLapNumber: source.bestLapNumber(of: session))
        let library = TrackLibrary.app
        let present = road.flatMap { $0.place == place ? $0 : nil }
        // Never one session's road behind another's lines.
        road = present
        let reading = Task.detached(priority: .userInitiated) { () -> CoachingRoad? in
            guard let edges = ReplayModel.edges(at: place.definitionKey, in: library), !Task.isCancelled
            else { return nil }
            if let present, present.edges == edges { return present }
            return ReplayModel.road(of: session, bestLapNumber: place.bestLapNumber, profiled: [:], edges: edges)
                .map { CoachingRoad(place: place, model: $0, edges: edges, gps: session.gpsQuality) }
        }
        let read = await withTaskCancellationHandler {
            await reading.value
        } onCancel: {
            reading.cancel()
        }
        guard !Task.isCancelled else { return }
        road = read
    }
}
