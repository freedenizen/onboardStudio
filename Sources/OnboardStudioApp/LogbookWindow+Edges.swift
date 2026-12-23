import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - A circuit's edges (#918)

extension LogbookWindow {
    /// Opens Track Edges… for the circuit and configuration keyed `key`; `nil` at a place that is no circuit the
    /// app knows, or with no lap there to show them along. What the card's button and Session ▸ Track Edges… call.
    func trackEdges(at key: String, title: String) -> (() -> Void)? {
        guard let circuit = AerialPhotoPlan.circuit(forKey: key),
            let sessions = EdgeMeasurementPlan.sessions(at: key, in: model.entries, gps: .app)
        else { return nil }
        return { model.trackEdges = TrackEdgesRequest(key: key, title: title, sessions: sessions, circuit: circuit) }
    }

    /// The circuit on show, as Session ▸ Name Turns… has it.
    var trackEdgesOnShow: (() -> Void)? {
        if view == .sessions, let circuit = cardCircuit { return trackEdges(at: circuit.key, title: circuit.title) }
        guard let entry = shownEntry else { return nil }
        return trackEdges(at: LogbookFilter.circuitKey(of: entry), title: entry.circuitTitle)
    }

    func trackEdgesSheet(_ request: TrackEdgesRequest) -> some View {
        TrackEdgesSheet(
            request: request, load: { await model.session(for: request.entry) },
            loadLaps: { try? await model.edgeLaps(of: request.sessions).laps?.get() },
            measureIfDue: { await model.measureEdgesIfDue(at: request.key) },
            getPhoto: { await model.getAerialPhoto(of: request.circuit) },
            getPicture: { try await model.measuringPicture(of: request.circuit, showing: request.entry) },
            keepMeasured: { model.keepMeasured($0, at: request.key, from: request.sessions) },
            save: { model.saveTrackEdges($0, for: request.key, undo: undoManager) })
    }
}
