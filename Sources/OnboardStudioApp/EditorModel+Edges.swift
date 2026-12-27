import Foundation
import ProjectModel
import TelemetryKit

/// The track library's definitions as an inspector reads them. One is a file of thousands of points once a
/// circuit has edges, and an inspector asks for it with every redraw; so each is kept until one is saved or
/// removed, wherever that was, and whoever asked is drawn again then.
@MainActor @Observable final class KeptTrackDefinitions {
    static let shared = KeptTrackDefinitions()

    /// Steps when a definition is saved or removed.
    private var changes = 0
    @ObservationIgnored private var read: [String: Result<TrackDefinition?, any Error>] = [:]
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    private init() {
        observer = NotificationCenter.default.addObserver(
            forName: .trackDefinitionsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.read = [:]
                self?.changes += 1
            }
        }
    }

    func definition(id: String) -> TrackDefinition? {
        // One that cannot be read leaves the one that ships with the app.
        do { return try definitionIfReadable(id: id) } catch { return TrackLibrary.app.builtInDefinition(id: id) }
    }

    /// Throws for one that is there and cannot be read, which is not to be taken for a circuit with none (#934).
    func definitionIfReadable(id: String) throws -> TrackDefinition? {
        _ = changes
        if let kept = read[id] { return try kept.get() }
        let definition = Result { try TrackLibrary.app.definitionIfReadable(id: id) }
        read[id] = definition
        return try definition.get()
    }
}

// MARK: - A project's copy of its circuit's edges (#918)

extension EditorModel {
    /// Copies the circuit's edges into the project for a file just added to it, whichever way its circuit
    /// was set up: also for one that brought its own start/finish, or whose circuit keeps nothing but edges.
    /// Not for a course timed in runs, which is laid out at a venue and is not the circuit.
    func bindCircuitEdges(to id: InputID) {
        guard case .data(let settings) = project.input(id)?.kind, !settings.timesRuns, let key = trackKey(for: id),
            let definition = trackLibrary.definition(id: key), settings.edgesDiffer(from: definition)
        else { return }
        updateInput(id, name: "Use the Circuit's Edges") {
            guard case .data(var settings) = $0.kind else { return }
            settings.takeEdges(of: definition)
            $0.kind = .data(settings)
        }
    }

    /// The edges kept for the circuit filed under `circuitID` and `configuration`: what a file moved there
    /// by hand takes, none when nobody has measured any.
    func circuitDefinition(_ circuitID: String?, configuration: String?) -> TrackDefinition? {
        circuitID.flatMap { trackLibrary.definition(id: CircuitKey.make($0, configuration: configuration)) }
    }

    /// What **Use the Circuit's Edges** offers `id`; `nil` when the project's are the circuit's, and for a file that
    /// has its session's: it takes those by itself, and would give up any other at the next change (#934).
    func circuitEdgesOffer(for id: InputID) -> CircuitEdgesOffer? {
        guard case .data(let settings) = project.input(id)?.kind, lapsSession(of: id) == nil,
            let match = circuit(for: id)
        else { return nil }
        let key = CircuitKey.make(match.circuit.id, configuration: settings.configuration)
        return CircuitEdgesOffer(
            circuit: CircuitKey.title(match.circuit.name, configuration: settings.configuration), settings: settings,
            definition: KeptTrackDefinitions.shared.definition(id: key))
    }

    /// Takes what is offered, as one step of Undo.
    func useCircuitEdges(for id: InputID) {
        guard let offer = circuitEdgesOffer(for: id), let key = trackKey(for: id) else { return }
        let definition = trackLibrary.definition(id: key)
        updateInput(id, name: offer.action) {
            guard case .data(var settings) = $0.kind else { return }
            settings.takeEdges(of: definition)
            $0.kind = .data(settings)
        }
    }
}
