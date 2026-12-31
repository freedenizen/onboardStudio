import Foundation
import ProjectModel
import TelemetryKit

extension ProjectLogbook {
    /// A data file with laps of its own that the driver has just timed in runs, or moved the lines of, or put back to
    /// laps, is read the same way in the Logbook (#552), so its session lists the runs the project shows and is on the
    /// course they were driven on. `loaded` is `project` as it was read, and `recorded` those of its sessions with the
    /// positions as recorded that it resampled or smoothed them of (`LoadedProject.asRecorded(_:)`, #935): without one
    /// nothing is written of that file, and it is still to be. Returns whether anything was written.
    ///
    /// Only what was changed in the window goes there, by `agreed`. The two need not agree: another video, or the
    /// Logbook itself, can have timed the session otherwise since this one was saved (#1014).
    ///
    /// Put back to laps, the session is noted to be timed by the video's line, if it has one (#985).
    public static func keepRuns(  // swiftlint:disable:this function_parameter_count
        of project: Project, read loaded: ProjectCompiler.LoadedProject,
        recorded: [InputID: TelemetrySession], agreed: inout RunAgreements,
        in logbook: Logbook, tracks: TrackLibrary
    ) -> Bool {
        var changed = false
        for input in project.dataInputs {
            // One that has its laps from the Logbook is another matter (`keep(runsOf:read:on:in:tracks:)`).
            guard let settings = input.dataSettings, !settings.followsLogbookLaps else { continue }
            let lines = RunLines(settings)
            // Lines given to the file since it was read are looked at once it is read by them.
            guard agreed.isChanged(input.id, video: lines),
                let session = recorded[input.id] ?? loaded.sessions[input.id],
                let read = loaded.project.input(input.id)?.dataSettings, RunLines(read) == lines,
                var entry = settings.logbookEntryID.flatMap({ logbook.entry(id: $0) })
            else { continue }
            if entry.runLines != lines {
                guard !session.positionsWorkedOn else { continue }
                entry.readRuns(lines, of: session, among: logbook.entries())
                // By the line it was read by: the video may have been given another since.
                entry.noteTiming(by: read, of: session, tracks: tracks)
                guard (try? logbook.save(entry)) != nil else { continue }
                changed = true
            }
            agreed.agree(on: lines, of: input.id)
        }
        return changed
    }
}
