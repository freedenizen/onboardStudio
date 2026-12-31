import Foundation
import ProjectModel
import TelemetryKit

/// A file added to a video, timed as one added to the Logbook itself is (#934): by the laps it counted, else by its
/// start gate, else by the line of its circuit, and split as that circuit is.
///
/// It may read the file several times, so it is made off the main actor, before the file is entered.
public struct TimedFile: Sendable {
    let timing: FileTiming
    /// What the file was read with, which can change before it is entered.
    private let settings: DataInputSettings
    private let mappings: AttributeMappingResolver
    /// The definitions its circuit has.
    private let kept: [TrackDefinition]

    /// Of `session`, the file at `url` as `settings` and `mappings` read it; `nil` for a course it recorded a start and
    /// a finish of, which is timed in runs. A line the driver has already set in the video times it, and is noted
    /// (#985): what the file counted is not what `session` has then.
    public init?(
        of session: TelemetrySession, at url: URL, settings: DataInputSettings, mappings: AttributeMappingResolver,
        tracks: TrackLibrary
    ) {
        guard RunLines(session.lapGeometry) == nil else { return nil }
        (self.settings, self.mappings) = (settings, mappings)
        // On the positions as recorded, whatever the video does with them (#935).
        var settings = settings
        settings.positionsAsRecorded = true
        var session = ProjectCompiler.asRecorded(session, at: url, settings: settings, mappings: mappings) ?? session
        kept = CircuitCatalog.identify(session).map { tracks.configurations(of: $0.circuit.id) } ?? []
        func read(_ line: LapLineSpec?, _ sectors: SectorSpec = SectorSpec(), _ turns: TrackDefinition? = nil)
            -> TelemetrySession?
        {
            var settings = settings
            (settings.lapLine, settings.sectors, settings.followsLogbookLaps) = (line, sectors, false)
            if let turns { settings.takeTurns(of: turns) }
            return try? ProjectCompiler.importData(at: url, settings: settings, mappings: mappings)
        }
        if let line = settings.lapLine {
            if session.crossedItsLine {
                timing = FileTiming(of: session, by: line, sectors: settings.sectors, among: kept) {
                    read(line, $1, $0)
                }
                return
            }
            // It times nothing: the file is timed as without it, by its own laps, its gate or its circuit's line.
            session = read(nil) ?? session
        }
        var timing = FileTiming(of: session, among: kept) { read($0) }
        let definition = kept.first { $0.configuration == timing.configuration }
        timing.take(definition) { read($0, $1, definition) }
        self.timing = timing
    }

    /// Whether it is the file as `settings` and `mappings` read it.
    public func isOf(_ settings: DataInputSettings, _ mappings: AttributeMappingResolver) -> Bool {
        self.settings == settings && self.mappings == mappings
    }

    /// Gives the entry the laps, and what timed them; nothing for one that nothing times but the circuit it is at.
    func time(_ entry: inout LogbookEntry) {
        entry.configuration = timing.configuration
        entry.readLaps(of: timing.session)
        entry.lapTiming = timing.timing
        // Its circuit's line was just tried, and gave it nothing: it is not offered to be timed by it.
        guard entry.isUntimed, timing.session.hasPosition else { return }
        entry.circuitLineTried = entry.circuitLine { key in kept.first { $0.id == key }?.startFinish }?.line
    }
}

extension SessionLapSetup {
    /// The same for a video that `file` has just been added to. The Logbook keeps no way of splitting runs, so a course
    /// in runs is split by the gates its file recorded, where it did.
    public func forAdding(_ file: TelemetrySession) -> SessionLapSetup {
        guard runFinishLine != nil, sectors == nil, let gates = file.recordedSectors else { return self }
        var setup = self
        setup.sectors = gates
        return setup
    }
}

extension ProjectLogbook {
    /// Puts the entry in runs between the lines of `settings`, or back to laps where they have none, as a video that
    /// has its laps from the Logbook has just been timed: `session` is the file read with them. Back in laps, what
    /// times them is noted, or the video would have nothing to follow.
    ///
    /// Returns whether it did. It does nothing with a session whose positions the video resampled or smoothed: that is
    /// to be the one `LoadedProject.asRecorded(_:)` gives (#935).
    public static func keep(
        runsOf settings: DataInputSettings, read session: TelemetrySession, on entry: inout LogbookEntry,
        in logbook: Logbook, tracks: TrackLibrary
    ) -> Bool {
        guard !session.positionsWorkedOn else { return false }
        let lines = RunLines(settings)
        entry.readRuns(lines, of: session, among: logbook.entries())
        entry.noteTiming(by: settings, of: session, tracks: tracks)
        return true
    }
}

extension LogbookEntry {
    /// Notes what `settings` time the laps by that were just read of `session`, the file read with them (#934): without
    /// it the Logbook would read other laps of the file than those listed (#985). Nothing for runs, which have their
    /// lines, nor for a line that was never crossed.
    mutating func noteTiming(by settings: DataInputSettings, of session: TelemetrySession, tracks: TrackLibrary) {
        guard !isRuns, !session.laps.isEmpty, session.crossedItsLine || settings.lapLine == nil else { return }
        lapTiming =
            settings.lapLine.map {
                SessionTiming(
                    by: $0, ofCircuit: LogbookReferences.circuitLine(for: self, in: tracks), sectors: settings.sectors)
            } ?? .file(sectors: settings.sectors)
    }
}

extension SessionTiming {
    /// By `line`: the circuit's, where that is the one its circuit has, else one of the session's own.
    init(by line: LapLineSpec, ofCircuit circuit: (line: LapLineSpec, configuration: String?)?, sectors: SectorSpec) {
        self =
            circuit?.line.isSameLine(as: line) == true
            ? .circuit(line, configuration: circuit?.configuration, sectors: sectors) : .own(line, sectors: sectors)
    }
}
