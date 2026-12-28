import Foundation
import ProjectModel
import TelemetryKit

/// What a video hands the Logbook of a session is timed on the positions as recorded (#935). A video that resamples or
/// smooths its data times its own laps on what came of that, so before it writes any there, its file is read once more
/// with everything the video says of it, its lines and its trim too, and the positions left alone. The laps are then
/// those the same video hands over without the smoothing.
extension ProjectCompiler {
    /// `session`, the file at `url` as `settings` and `mappings` read it, for the Logbook: itself, unless its positions
    /// were worked on; `nil` when they were and the file cannot be read again. Not for the main thread.
    static func asRecorded(
        _ session: TelemetrySession, at url: URL, settings: DataInputSettings, mappings: AttributeMappingResolver
    ) -> TelemetrySession? {
        guard session.positionsWorkedOn else { return session }
        var settings = settings
        settings.positionsAsRecorded = true
        guard var read = try? importData(at: url, settings: settings, mappings: mappings) else { return nil }
        read.traffic = session.traffic
        return read
    }
}

extension ProjectCompiler.LoadedProject {
    /// Those of the inputs `ids` whose positions were resampled or smoothed, with them as recorded, as `ProjectLogbook`
    /// wants them. One whose file cannot be read is left out, and nothing of it is written then. Reads files, so it is
    /// not for the main thread.
    public func asRecorded(_ ids: Set<InputID>) -> [InputID: TelemetrySession] {
        var recorded: [InputID: TelemetrySession] = [:]
        for input in project.dataInputs where ids.contains(input.id) {
            guard let settings = input.dataSettings, let session = sessions[input.id], session.positionsWorkedOn
            else { continue }
            recorded[input.id] = ProjectCompiler.asRecorded(
                session, at: location.resolve(input.source), settings: settings,
                mappings: ProjectCompiler.attributeMappings(for: settings, in: project, global: globalAttributeMappings)
            )
        }
        return recorded
    }

    /// The inputs whose start and finish of runs, or whose going back to laps, are to be written to the Logbook, as
    /// `ProjectLogbook.keepRuns` and `keep(runsOf:)` do, and whose sessions are not as recorded.
    public func runsToReadAsRecorded(agreed: RunAgreements, in logbook: Logbook) -> Set<InputID> {
        Set(
            project.dataInputs.filter { input in
                guard sessions[input.id]?.positionsWorkedOn == true, let settings = input.dataSettings,
                    let entry = settings.logbookEntryID.flatMap({ logbook.entry(id: $0) })
                else { return false }
                let lines = RunLines(settings)
                return settings.followsLogbookLaps
                    ? agreed.step(of: input.id, video: lines, session: entry) == .write
                    : agreed.isChanged(input.id, video: lines) && entry.runLines != lines
            }.map(\.id))
    }
}
