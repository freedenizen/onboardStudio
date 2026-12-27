import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - The circuit of a data file, for one whose laps are the video's own

extension EditorModel {
    /// Called after every compile: names the circuit a freshly added file was recorded at and,
    /// if that circuit has a saved definition, applies its start/finish line and sectors.
    ///
    /// **Only for a file the user just added.** Opening a saved project must never do this, or a
    /// definition saved last week would silently change how a project renders today.
    func applyPendingTrackDefinition() {
        // One about to be entered in the Logbook has its laps from there (`setUpLaps(of:)`).
        guard let id = pendingTrackLookup, sessions[id] != nil, !pendingLogbook.contains(where: { $0.id == id })
        else { return }
        pendingTrackLookup = nil
        lookUpTrack(ofAdded: id)
    }

    func lookUpTrack(ofAdded id: InputID) {
        guard let session = sessions[id] else { return }
        // Part of adding the file, in its step of Undo (#867).
        asPartOfAdding([id]) { applyTrackDefinition(to: id, session: session) }
        asPartOfAdding([id]) { bindCircuitEdges(to: id) }
    }

    private func applyTrackDefinition(to id: InputID, session: TelemetrySession) {
        // The file's own gates outrank both a saved definition and anything derived from the
        // trace: the logger recorded where the line actually is, and no guess beats that (#71).
        if applyLapGeometry(of: session, to: id) { return }
        guard let match = CircuitCatalog.identify(session) else { return }
        // Which configuration it drove, from where its turns are (#549); the unnamed one if unclear.
        let configuration = ConfigurationMatch.configuration(
            of: session, among: trackLibrary.configurations(of: match.circuit.id))
        let key = CircuitKey.make(match.circuit.id, configuration: configuration)
        // A definition that only keeps a plan says nothing of the circuit's shape (#458).
        guard let definition = trackLibrary.definition(id: key), definition.hasGeometry else {
            updateInput(id, name: "Identify Circuit") {
                guard case .data(var settings) = $0.kind else { return }
                settings.circuitID = match.circuit.id
                settings.configuration = configuration
                $0.kind = .data(settings)
            }
            // A file that brought no laps of its own would otherwise open with nothing to time
            // against, leaving the driver to author a line from six decimal places. Only ever for
            // a file just added, and only when there is nothing to overrule.
            let recognised = "Recognised \(match.circuit.displayName)."
            if session.laps.isEmpty, suggestStartFinish(for: id) {
                statusMessage = recognised + " " + (statusMessage ?? "")
            } else {
                statusMessage = recognised
            }
            return
        }
        updateInput(id, name: "Apply Track Definition") {
            guard case .data(var settings) = $0.kind else { return }
            settings.circuitID = match.circuit.id
            settings.configuration = configuration
            if let line = definition.startFinish { settings.lapLine = line }
            settings.sectors = definition.sectors
            settings.cornerLabels = definition.cornerLabels
            settings.turnNames = definition.turnNames
            settings.turnsSetByHand = definition.turnsSetByHand
            $0.kind = .data(settings)
        }
        let place = CircuitKey.title(definition.name, configuration: configuration)
        // One kept for its sectors or its turns alone (#934) gives a file without laps nothing to time it by.
        if definition.startFinish == nil, session.laps.isEmpty, suggestStartFinish(for: id) {
            statusMessage = "Recognised \(place). " + (statusMessage ?? "")
            return
        }
        statusMessage = "Recognised \(place) and used your saved \(definition.setupWords)."
    }

    /// The circuit a data input is at: what the project recorded, else what the file looks like.
    func circuit(for id: InputID) -> CircuitCatalog.Match? {
        guard let session = sessions[id] else { return nil }
        if case .data(let settings) = project.input(id)?.kind, let recorded = settings.circuitID,
            let circuit = CircuitCatalog.circuit(id: recorded)
        {
            return CircuitCatalog.match(circuit, to: session)
        }
        return CircuitCatalog.identify(session)
    }

    /// Saves this input's start/finish line and sectors against its circuit, for next time.
    func saveTrackDefinition(for id: InputID) {
        guard case .data(let settings) = project.input(id)?.kind, let match = circuit(for: id) else { return }
        let definition = TrackDefinition(
            circuitID: match.circuit.id, configuration: settings.configuration, name: match.circuit.name,
            latitude: match.circuit.latitude,
            longitude: match.circuit.longitude, startFinish: settings.lapLine, sectors: settings.sectors,
            cornerLabels: settings.cornerLabels, turnNames: settings.turnNames,
            turnsSetByHand: settings.turnsSetByHand)
        do {
            try trackLibrary.saveSetup(definition)
            statusMessage = "Saved the start/finish, sectors and turn names for \(definition.title)."
        } catch {
            statusMessage = "Could not save the track: \(error.localizedDescription)"
        }
    }

    func forgetTrackDefinition(for id: InputID) {
        guard let match = circuit(for: id) else { return }
        try? trackLibrary.remove(id: trackKey(for: id) ?? match.circuit.id)
        statusMessage = "Forgot the saved settings for \(match.circuit.name)."
    }
}
