import Foundation
import ProjectModel
import TelemetryKit

extension ProjectLogbook {
    /// A data file with laps of its own that the driver has just timed in runs, or moved the lines of, or put back to
    /// laps, is read the same way in the Logbook (#552), so its session lists the runs the project shows and is on the
    /// course they were driven on. `loaded` is `project` as it was read. Returns whether anything was written.
    ///
    /// Only what was changed in the window goes there, by `agreed`. The two need not agree: another video, or the
    /// Logbook itself, can have timed the session otherwise since this one was saved (#1014).
    public static func keepRuns(
        of project: Project, read loaded: ProjectCompiler.LoadedProject, agreed: inout RunAgreements,
        in logbook: Logbook
    ) -> Bool {
        var changed = false
        for input in project.dataInputs {
            // One that has its laps from the Logbook is another matter (`keep(runsOf:read:on:in:tracks:)`).
            guard let settings = input.dataSettings, !settings.followsLogbookLaps else { continue }
            let lines = RunLines(settings)
            // Lines given to the file since it was read are looked at once it is read by them.
            guard agreed.isChanged(input.id, video: lines), let session = loaded.sessions[input.id],
                let read = loaded.project.input(input.id)?.dataSettings, RunLines(read) == lines,
                var entry = settings.logbookEntryID.flatMap({ logbook.entry(id: $0) })
            else { continue }
            if entry.runLines != lines {
                entry.readRuns(lines, of: session, among: logbook.entries())
                guard (try? logbook.save(entry)) != nil else { continue }
                changed = true
            }
            agreed.agree(on: lines, of: input.id)
        }
        return changed
    }
}
