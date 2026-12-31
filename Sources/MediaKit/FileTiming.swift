import Foundation
import ProjectModel
import TelemetryKit

/// How a file added to the Logbook is timed (#934): by the laps it counted itself, else by the start gate
/// it recorded, else by the line of its circuit — that of the configuration it was driven on (#983).
struct FileTiming {
    /// The file read with that timing.
    var session: TelemetrySession
    /// What timed its laps; `nil` for a file nothing times.
    var timing: SessionTiming?
    /// The start gate of the file, when that is what times it.
    private var gate: LapLineSpec?
    /// The configuration it was driven on, of those the circuit has; `nil` for the usual layout.
    var configuration: String?

    /// Reads the file with a start/finish line; `nil` when it cannot be read.
    typealias Reading = (LapLineSpec) -> TelemetrySession?

    /// The timing of `file`, the file read as it is, at a circuit `kept` has the definitions of.
    init(of file: TelemetrySession, among kept: [TrackDefinition], reading: Reading) {
        if !file.laps.isEmpty {
            self.init(session: file, timing: .file(), among: kept)
        } else if let (session, gate) = Self.byGate(of: file, reading: reading) {
            self.init(session: session, timing: .file(), among: kept)
            self.gate = gate
        } else {
            self = Self.byCircuit(among: kept, reading: reading) ?? FileTiming(session: file)
        }
    }

    /// The timing of `session`, a file that `line`, set for it, has timed and split into `sectors`. Where those are three
    /// equal parts, which nobody need have chosen, the circuit's own are what the video takes too: `reading` reads the
    /// file by the line and those.
    init(
        of session: TelemetrySession, by line: LapLineSpec, sectors: SectorSpec, among kept: [TrackDefinition],
        reading: (TrackDefinition, SectorSpec) -> TelemetrySession?
    ) {
        self.init(session: session, timing: nil, among: kept)
        let definition = kept.first { $0.configuration == configuration }
        var sectors = sectors
        if sectors.cut == SectorSpec(), let definition, definition.sectors.cut != SectorSpec(),
            let again = reading(definition, definition.sectors)
        {
            (self.session, sectors) = (again, definition.sectors)
        }
        let its = definition?.startFinish == nil ? kept.first { $0.configuration == nil } : definition
        timing = SessionTiming(
            by: line, ofCircuit: its.flatMap { its in its.startFinish.map { ($0, its.configuration) } },
            sectors: sectors)
        if self.session.turnNames.isEmpty, let definition { takeTurns(of: definition) }
    }

    private init(session: TelemetrySession, timing: SessionTiming? = nil, configuration: String? = nil) {
        (self.session, self.timing, self.configuration) = (session, timing, configuration)
    }

    private init(session: TelemetrySession, timing: SessionTiming?, among kept: [TrackDefinition]) {
        self.init(
            session: session, timing: timing,
            configuration: ConfigurationMatch.configuration(of: session, among: kept))
    }

    /// Takes the turns and the sectors of `definition`, that of the configuration the file was driven on, and
    /// says which sectors its laps are split into: the circuit's, else those of the gates the file recorded,
    /// which are not the circuit's and are noted as the file's, else three equal parts. Gates that a lap does not come
    /// by are passed over, all of them: a logger can still hold those of another track.
    ///
    /// `reading` reads the file with a line and sectors: only sectors other than three equal parts ask for it.
    mutating func take(
        _ definition: TrackDefinition?, reading: (LapLineSpec?, SectorSpec) -> TelemetrySession?
    ) {
        timing?.sectors = SectorSpec()
        if let definition { takeTurns(of: definition) }
        guard timing != nil else { return }
        if definition?.hasChosenSectors != true, let gates = session.recordedSectors, session.drives(gates),
            let again = reading(timing?.line ?? gate, gates)
        {
            session = again
            timing = timing?.split(byFileGates: gates)
        } else if let sectors = definition?.sectors, sectors.cut != SectorSpec(),
            let again = reading(timing?.line ?? gate, sectors)
        {
            session = again
            timing?.sectors = sectors
        }
    }

    private mutating func takeTurns(of definition: TrackDefinition) {
        session.turnNames = definition.turnNames
        session.turnsSetByHand = definition.turnsSetByHand
        session.cornerLabels = definition.cornerLabels
    }

    /// The file timed by the start gate it recorded; `nil` when it has none, or was never driven a whole
    /// lap from it. One with a finish somewhere else is timed in runs, not here.
    static func byGate(
        of file: TelemetrySession, reading: Reading
    ) -> (session: TelemetrySession, gate: LapLineSpec)? {
        guard let gate = file.startGate, let session = reading(gate), session.hasACompleteLap else { return nil }
        return (session, gate)
    }

    /// The file timed by the line of the configuration it was driven on (#983). Which one that is shows in
    /// its turns, and those only on a lap: so every configuration's line is tried, and the turns are read
    /// from the laps it gives.
    private static func byCircuit(among kept: [TrackDefinition], reading: Reading) -> FileTiming? {
        // The usual layout first, then by name: which definition was saved last is no reason.
        let definitions = kept.sorted { ($0.configuration ?? "") < ($1.configuration ?? "") }
        let tried = definitions.compactMap { definition -> (configuration: String?, timed: FileTiming)? in
            guard let line = definition.startFinish, let session = reading(line) else { return nil }
            let timing = SessionTiming.circuit(line, configuration: definition.configuration)
            return (
                definition.configuration,
                FileTiming(session: session, timing: session.crossedItsLine ? timing : nil, among: kept)
            )
        }
        let usual = tried.first { $0.configuration == nil }?.timed
        let whole = tried.filter(\.timed.session.hasACompleteLap)
        if let found = whole.first(where: { $0.timed.configuration != nil }) {
            // By that configuration's own line, when it has one that times the file.
            var timed = whole.first { $0.configuration == found.timed.configuration }?.timed ?? found.timed
            timed.configuration = found.timed.configuration
            return timed
        }
        // Turns say nothing of a configuration that names none, only its line does: when that is the only one
        // the car came round to, and the usual layout has a line it did not, it drove that configuration.
        // Unless those laps drive the turns the usual layout names: then it is that one's line that is off.
        if let usual, !usual.session.hasACompleteLap, whole.count == 1, var only = whole.first?.timed,
            let configuration = whole.first?.configuration,
            kept.first(where: { $0.configuration == configuration })?.turnNames.isEmpty == true,
            kept.first(where: { $0.configuration == nil }).map({ ConfigurationMatch.drives(only.session, $0) })
                != true
        {
            only.configuration = configuration
            return only
        }
        return usual
    }
}

extension TelemetrySession {
    /// The start gate its file recorded, as a line; `nil` when there is none, and for a course with its
    /// finish somewhere else, which is timed in runs.
    var startGate: LapLineSpec? {
        lapGeometry.finish == nil ? lapGeometry.start.map(LapLineSpec.init(gate:)) : nil
    }

    /// The sectors between the gates its file recorded on the way round; `nil` for a file with none.
    var recordedSectors: SectorSpec? {
        let gates = lapGeometry.splits
        guard !gates.isEmpty else { return nil }
        return SectorSpec(mode: .manual, count: gates.count + 1, lines: gates.map(LapLineSpec.init(gate:)))
    }

    /// Whether a lap comes by every one of `gates`, of which there are as many as a circuit can have.
    fileprivate func drives(_ gates: SectorSpec) -> Bool {
        guard SectorSpec.counts.contains(gates.lines.count + 1) else { return false }
        return Sectors.gateDistances(of: gates.lines.map(ProjectCompiler.finishLine), session: self)
            .allSatisfy { $0 != nil }
    }

    fileprivate var hasACompleteLap: Bool { laps.contains(where: \.isComplete) }
}
