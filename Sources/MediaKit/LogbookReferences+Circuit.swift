import Foundation
import ProjectModel
import TelemetryKit

/// A session of the Logbook brought up to its circuit's start/finish line and sectors as they are now (#934).
extension LogbookReferences {
    /// Times the entry by its circuit's line as `tracks` has it, on the entry alone, when it is timed by the circuit's
    /// line and that has moved since, or when nothing has timed it yet. It goes on leaving out as many first
    /// crossings as it did. `.nothingToDo` for one timed by its file or a line of its own, or by this line already;
    /// `.missing` and `.unreadable` as `retime` has them; a line that gives its positions no laps is noted as tried. Written by
    /// `LogbookFigureWriter`, with the laps.
    public static func followLine(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary?
    ) -> MappingReadingQueue.Outcome {
        guard let tracks, !entry.isRuns, let circuit = circuitLine(for: entry, in: tracks) else { return .nothingToDo }
        var line = circuit.line
        if let noted = entry.lapTiming {
            guard noted.source == .circuit, let was = noted.line, !was.isSameLine(as: line) else { return .nothingToDo }
            line = line.leavingOut(was.ignoreFirstCrossings)
        } else {
            guard entry.isUntimed else { return .nothingToDo }
        }
        let timing = SessionTiming.circuit(
            line, configuration: circuit.configuration, sectors: circuitSectors(for: entry, in: tracks)
        ).keepingFileSectors(of: entry.lapTiming)
        let (outcome, session) = retiming(&entry, by: timing, through: mappings, tracks: tracks)
        // Not of a file that gives no position, as one mapped otherwise may.
        if outcome == .unreadable, session?.hasPosition == true { entry.circuitLineTried = circuit.line }
        return outcome
    }

    /// Has the entry follow its circuit's line and its sectors: `followLine`, and `followSectors` for one that the line
    /// does not time. Written with the laps.
    public static func followBoth(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary?
    ) -> MappingReadingQueue.Outcome {
        let timed = followLine(of: &entry, through: mappings, tracks: tracks)
        guard timed != .missing else { return timed }
        // One the line gives no laps keeps those it has, and they are split as the circuit is.
        let split = followSectors(of: &entry, through: mappings, tracks: tracks)
        return timed == .nothingToDo ? split : timed
    }

    /// Splits the entry's laps as its circuit's sectors are now, on the entry alone: the sectors noted, their times
    /// and the optimal lap they make. Never the laps: `.unreadable`, with the entry as it was, when its file does not
    /// give them as they are listed. Written by `LogbookFigureWriter`.
    public static func followSectors(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary?
    ) -> MappingReadingQueue.Outcome {
        guard let tracks, !entry.isRuns, entry.completeLapCount > 0 else { return .nothingToDo }
        let sectors = circuitSectors(for: entry, in: tracks)
        guard entry.lapTiming == nil || entry.lapTiming?.sectors != sectors else { return .nothingToDo }
        guard entry.resolveFile() != nil else { return .missing }
        // One of an earlier build does not say what timed its laps: found out first.
        guard var timing = entry.lapTiming ?? loadTimed(entry, through: mappings, tracks: tracks)?.timing
        else { return .missing }
        timing.sectors = sectors
        guard let session = read(entry, by: timing, through: mappings, tracks) else { return .missing }
        guard entry.timesLapsAlike(session), session.crossedItsLine else { return .unreadable }
        entry.readSectors(of: session)
        entry.lapTiming = timing
        return .read
    }
}
