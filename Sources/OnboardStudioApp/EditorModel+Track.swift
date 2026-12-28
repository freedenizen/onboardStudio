import AppKit
import Foundation
import ProjectModel
import RenderKit
import TelemetryKit

// MARK: - The start/finish line, and track definitions as files

extension TrackLibrary {
    /// The app's circuits: the user's own, or the UI tests' scratch folder.
    static var app: TrackLibrary {
        // The definitions that ship with the app sit behind the driver's own (#584); a UI test
        // reads none, so what ships cannot change what a test finds at a fixture's circuit.
        TrackLibrary(
            directory: UITestSupport.tracksDirectory, builtIn: UITestSupport.isActive ? nil : TrackLibrary.bundled)
    }
}

extension EditorModel {
    /// Uses the start/finish and sector gates a file carried, for a file just added that has no
    /// line of its own yet (#71). Returns whether it had any.
    ///
    /// Only for a file *being added*: opening a saved project must keep the line it was saved
    /// with, whatever the file says.
    @discardableResult
    func applyLapGeometry(of session: TelemetrySession, to id: InputID) -> Bool {
        guard let start = session.lapGeometry.start else { return false }
        guard case .data(let existing)? = project.input(id)?.kind, existing.lapLine == nil else { return false }
        let splits = session.lapGeometry.splits
        let finish = session.lapGeometry.finish
        updateInput(id, name: finish == nil ? "Use the File's Start/Finish" : "Use the File's Start and Finish") {
            guard case .data(var settings) = $0.kind else { return }
            settings.lapLine = Self.lapLine(from: start)
            // A separate finish gate is a point-to-point course: timed in runs (#552).
            settings.runFinishLine = finish.map(Self.lapLine(from:))
            if !splits.isEmpty {
                settings.sectors = SectorSpec(
                    mode: .manual, count: splits.count + 1, lines: splits.map(Self.lapLine(from:)))
            }
            $0.kind = .data(settings)
        }
        let sectors = splits.isEmpty ? "" : " and \(splits.count + 1) sectors"
        statusMessage =
            finish == nil
            ? "Used the start/finish line\(sectors) this file was recorded with."
            : "Used the start and finish lines\(sectors) this file was recorded with; it is timed in runs."
        return true
    }

    /// A gate as the lap detector wants it: the middle of the line, and how far it reaches either
    /// side. The heading is deliberately left unset — a gate says where the line is and not which
    /// way the car crosses it, and the two perpendiculars are equally consistent with it.
    static func lapLine(from gate: LapGate) -> LapLineSpec { LapLineSpec(gate: gate) }

    /// Offers the line the data itself suggests, so a session opens with something workable rather
    /// than with nothing.
    ///
    /// The driver corrects a proposal instead of authoring one from scratch, which is the whole
    /// point: the trace already shows where the laps repeat.
    ///
    /// Returns whether there was anything to suggest, so a caller can say so in its own words.
    @discardableResult
    func suggestStartFinish(for id: InputID) -> Bool {
        guard let session = sessions[id] else { return false }
        guard let suggestion = StartFinishFinder.suggest(in: session) else {
            statusMessage = "Nothing in this file looks like a lap, so there is no line to suggest."
            return false
        }
        let line = suggestion.line
        updateInput(id, name: "Suggest Start/Finish") {
            guard case .data(var settings) = $0.kind else { return }
            settings.lapLine = LapLineSpec(
                latitude: line.latitude, longitude: line.longitude, headingDegrees: line.headingDegrees,
                halfWidthMeters: line.halfWidthMeters,
                headingToleranceDegrees: line.headingToleranceDegrees,
                ignoreFirstCrossings: settings.lapLine?.ignoreFirstCrossings ?? 0)
            $0.kind = .data(settings)
        }
        statusMessage = suggestion.summary
        return true
    }

    /// Offers the start and finish of a point-to-point course the driving suggests (#552): the
    /// start where runs set off from a standstill, the finish where they ended. The input is then
    /// timed in runs between them, as one step of Undo called `name`.
    ///
    /// Returns whether there was anything to suggest, so a caller can fall back on something else.
    @discardableResult
    func suggestRunLines(for id: InputID, name: String = "Suggest Start and Finish") -> Bool {
        guard let session = sessions[id], let suggestion = RunLineFinder.suggest(in: session) else {
            statusMessage = "No run in this file sets off from a standstill, so there is no start or finish to suggest."
            return false
        }
        updateInput(id, name: name) {
            guard case .data(var settings) = $0.kind else { return }
            settings.lapLine = Self.lapLine(from: suggestion.start)
            settings.runFinishLine = Self.lapLine(from: suggestion.finish)
            $0.kind = .data(settings)
        }
        statusMessage = suggestion.summary
        return true
    }

    static func lapLine(from line: FinishLine) -> LapLineSpec {
        LapLineSpec(
            latitude: line.latitude, longitude: line.longitude, headingDegrees: line.headingDegrees,
            halfWidthMeters: line.halfWidthMeters, headingToleranceDegrees: line.headingToleranceDegrees)
    }

    /// Writes this input's circuit, line, sectors and corner names, and the circuit's edges when it
    /// has them (#918), to a file to hand to someone.
    func exportTrackDefinition(for id: InputID) {
        guard let definition = trackDefinition(for: id) else { return }
        guard let url = OpenPanels.chooseTrackDestination(suggestedName: definition.name) else { return }
        do {
            try TrackLibrary.write(trackLibrary.forSharing(definition), to: url)
            let edges = trackLibrary.definition(id: definition.id)?.edges
            statusMessage = "Exported \(definition.name).\(edges?.leftOutOfExport ?? "")"
        } catch {
            statusMessage = "Could not export the track: \(error.localizedDescription)"
        }
    }

    /// Reads someone else's definition and applies it to this input, keeping it for next time.
    ///
    /// Applying on the spot is right here and wrong in `applyPendingTrackDefinition`: choosing a
    /// file from a panel is the driver asking for this project to change, where merely opening a
    /// saved project is not.
    func importTrackDefinition(for id: InputID) {
        guard let url = OpenPanels.chooseTrack() else { return }
        let definition: TrackDefinition
        do {
            definition = try TrackLibrary.read(from: url)
        } catch {
            statusMessage = "Could not read that track definition: \(error.localizedDescription)"
            return
        }
        try? trackLibrary.saveImported(definition)
        let kept = trackLibrary.definition(id: definition.id)
        let recognised = circuit(for: id)?.circuit.id
        updateInput(id, name: "Import Track Definition") {
            guard case .data(var settings) = $0.kind else { return }
            settings.takeImported(definition, kept: kept, recognised: recognised)
            $0.kind = .data(settings)
        }
        statusMessage = "Imported \(definition.name) and kept it for next time."
    }

    /// What would be saved or exported for this input: the circuit if one is known, otherwise the
    /// place the file was recorded.
    ///
    /// A club circuit, an airfield or a car park is not in the bundled list and never will be, and
    /// a definition for one is exactly as worth sharing as a definition for Silverstone.
    func trackDefinition(for id: InputID) -> TrackDefinition? {
        guard case .data(let settings) = project.input(id)?.kind else { return nil }
        if let match = circuit(for: id) {
            return TrackDefinition(
                circuitID: match.circuit.id, configuration: settings.configuration, name: match.circuit.name,
                latitude: match.circuit.latitude,
                longitude: match.circuit.longitude, startFinish: settings.lapLine, sectors: settings.sectors,
                cornerLabels: settings.cornerLabels, turnNames: settings.turnNames,
                turnsSetByHand: settings.turnsSetByHand)
        }
        guard let session = sessions[id], let latitude = session[.latitude]?.values.first,
            let longitude = session[.longitude]?.values.first
        else { return nil }
        return TrackDefinition(
            name: project.input(id)?.label ?? "Track", latitude: latitude, longitude: longitude,
            startFinish: settings.lapLine, sectors: settings.sectors, cornerLabels: settings.cornerLabels,
            turnNames: settings.turnNames, turnsSetByHand: settings.turnsSetByHand)
    }

    // MARK: - Placing the line on the map

    /// The map object the line is placed on, the projection it was drawn with, and the line itself.
    ///
    /// `nil` whenever the gesture cannot mean anything — nothing being edited, no line yet, or no
    /// track map on screen to point at.
    var startFinishTarget: StartFinishTarget? {
        // Only while this input is the one being looked at, or the mode would stay on with no
        // control anywhere on screen to turn it off again.
        guard let id = startFinishEditing, id == selectedInputID, let session = sessions[id] else { return nil }
        guard case .data(let settings) = project.input(id)?.kind, let line = settings.lapLine else { return nil }
        // The Logbook's line is moved there (#934); only the start of runs is placed here.
        guard settings.timesRuns || lapsSession(of: id) == nil else { return nil }
        // It has to be a map of *this* input's trace. A map bound to another input is somewhere
        // else entirely, and a map bound to none draws nothing at all to point at.
        guard
            let object = resolvedObjects.first(where: {
                guard case .trackMap = $0.kind else { return false }
                return $0.isVisible && $0.inputID == id
            })
        else { return nil }
        guard case .trackMap(let params) = object.kind,
            let projection = projection(of: session, params: params, for: id)
        else { return nil }
        return StartFinishTarget(input: id, object: object, projection: projection, line: line)
    }

    /// The map's projection, built once per set of map options rather than once per redraw.
    ///
    /// `startFinishTarget` is read on every SwiftUI update, and building a projection walks the
    /// whole trace — tens of thousands of samples on a track day — which is not a thing to do
    /// sixty times a second while the video plays underneath it.
    private func projection(of session: TelemetrySession, params: TrackMapParams, for id: InputID)
        -> TrackProjection?
    {
        let key = MapProjectionKey(input: id, params: params, samples: session[.latitude]?.count ?? 0)
        if let cached = cachedProjection, cached.key == key { return cached.projection }
        guard let built = TrackProjection(session: session, params: params) else { return nil }
        cachedProjection = (key, built)
        return built
    }

    /// Records where a drag on the map left the line.
    func placeStartFinish(_ line: LapLineSpec, for id: InputID) {
        updateInput(id, name: "Place Start/Finish") {
            guard case .data(var settings) = $0.kind else { return }
            settings.lapLine = line
            $0.kind = .data(settings)
        }
    }

    /// The corners this data input's reference lap has, for naming them.
    func corners(for id: InputID) -> [Corner] {
        guard let session = sessions[id], let reference = Sectors.referenceLap(in: session) else { return [] }
        return session.agreedCorners(of: reference)
    }

    /// Names the `index`-th corner of `id`'s lap, pinning the name to where the corner is (#548).
    ///
    /// The first name pinned takes over from the list a project from before kept, which is then
    /// emptied: the pinned names start as that list, so nothing on the map changes but the one
    /// name, and a list nobody reads would only confuse the next person to look at the file.
    ///
    /// Not of a file that has its session's laps: a name typed before it took them comes as its field goes (#934).
    func setCornerLabel(_ label: String, at index: Int, for id: InputID) {
        guard lapsSession(of: id) == nil else { return }
        let corners = corners(for: id)
        updateInput(id, name: "Name Corner") {
            guard case .data(var settings) = $0.kind else { return }
            settings.turnNames = CornerNaming.renaming(
                index, to: label, corners: corners, pinned: settings.turnNames, legacy: settings.cornerLabels)
            if !settings.turnNames.isEmpty { settings.cornerLabels = [] }
            $0.kind = .data(settings)
        }
    }

    /// Which of the circuit's configurations `id` drove (#549); `nil` for the unnamed one.
    func configuration(for id: InputID) -> String? {
        guard case .data(let settings) = project.input(id)?.kind else { return nil }
        return settings.configuration
    }

    /// What `id`'s circuit and configuration are kept under in the track library; `nil` when the
    /// circuit is not one the catalogue knows.
    func trackKey(for id: InputID) -> String? {
        circuit(for: id).map { CircuitKey.make($0.circuit.id, configuration: configuration(for: id)) }
    }

    /// Files `id` under one of its circuit's configurations, or the unnamed one for a blank name.
    ///
    /// The configuration's saved start/finish, sectors and turn names come with it, in the same
    /// step of Undo: choosing one is the driver asking for this project to change, as importing a
    /// definition is — unlike opening a saved project, which never applies anything.
    func setConfiguration(_ name: String, for id: InputID) {
        let cleaned = CircuitKey.cleaned(name)
        let configuration = cleaned.isEmpty ? nil : cleaned
        guard configuration != self.configuration(for: id), lapsSession(of: id) == nil else { return }
        let saved = circuit(for: id).flatMap {
            trackLibrary.definition(id: CircuitKey.make($0.circuit.id, configuration: configuration))
        }
        updateInput(id, name: "Change Configuration") {
            guard case .data(var settings) = $0.kind else { return }
            settings.configuration = configuration
            if let saved, saved.hasGeometry {
                if let line = saved.startFinish { settings.lapLine = line }
                settings.sectors = saved.sectors
                settings.cornerLabels = saved.cornerLabels
                settings.turnNames = saved.turnNames
                settings.turnsSetByHand = saved.turnsSetByHand
            }
            // Another layout's edges are not this one's, even where nobody has measured these (#918).
            settings.takeEdges(of: saved)
            $0.kind = .data(settings)
        }
        if let saved, saved.hasGeometry {
            statusMessage = "Used the saved start/finish, sectors and turn names for \(saved.title)."
        }
    }

    /// The configurations named at `id`'s circuit, in the library and the logbook.
    func knownConfigurations(for id: InputID) -> [String] {
        guard let match = circuit(for: id) else { return [] }
        return LogbookFilter.configurations(
            at: match.circuit.id, in: AppLogbook.shared.entries(), definitions: trackLibrary.all())
    }

    /// The circuit's definition, when its turns are not the ones `id` has (#794): what **Use the
    /// Circuit's Turns** offers. Never applied on its own — opening a project changes nothing. `nil` too for a
    /// file that has its session's, which takes them by itself (#934).
    func circuitTurns(for id: InputID) -> TrackDefinition? {
        guard case .data(let settings) = project.input(id)?.kind, lapsSession(of: id) == nil,
            let key = trackKey(for: id),
            let definition = trackLibrary.definition(id: key), settings.turnsDiffer(from: definition)
        else { return nil }
        return definition
    }

    /// Gives `id` the circuit's turns, as one step of Undo.
    func useCircuitTurns(for id: InputID) {
        guard let definition = circuitTurns(for: id) else { return }
        updateInput(id, name: "Use the Circuit's Turns") {
            guard case .data(var settings) = $0.kind else { return }
            settings.takeTurns(of: definition)
            $0.kind = .data(settings)
        }
    }

    /// Whether `id`'s turns are the circuit's, set by hand (#794), rather than found on its laps.
    func turnsSetByHand(for id: InputID) -> Bool {
        guard case .data(let settings) = project.input(id)?.kind else { return false }
        return settings.turnsSetByHand
    }

    /// What each corner of `id`'s reference lap is called, and why (#548).
    func cornerNames(for id: InputID) -> [CornerName] {
        guard let session = sessions[id] else { return [] }
        return session.cornerNames(for: corners(for: id))
    }
}

/// What a cached map projection was built for. The sample count stands in for the session: a
/// reload that changes the trace changes it, and comparing whole channels every redraw would cost
/// more than rebuilding.
struct MapProjectionKey: Equatable {
    let input: InputID
    let params: TrackMapParams
    let samples: Int
}

/// Everything the preview needs to draw and drag a start/finish line, gathered once.
struct StartFinishTarget {
    let input: InputID
    let object: DisplayObject
    let projection: TrackProjection
    let line: LapLineSpec
}

extension StartFinishFinder.Suggestion {
    /// How the suggestion is explained: where it came from and how well it held up, because a line
    /// the app proposed has to be checked, not trusted.
    var summary: String {
        let origin = source == .fileLaps ? "the lap numbers in the file" : "where the trace repeats"
        return String(
            format: "Suggested a start/finish from %@: %d laps, within %.1f%%.", origin, laps, spread * 100)
    }
}
