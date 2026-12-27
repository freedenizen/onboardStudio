import Foundation
import ProjectModel
import TelemetryKit

extension ProjectLogbook {
    /// A data file with laps of its own that the driver has since timed in runs, or moved the lines of, or put back to
    /// laps, is read the same way in the Logbook (#552), so its session lists the runs the project shows and is on the
    /// course they were driven on. `sessions` are the files of `project` as they were read. Returns whether anything was
    /// written.
    public static func keepRuns(
        of project: Project, read sessions: [InputID: TelemetrySession], in logbook: Logbook
    ) -> Bool {
        var changed = false
        for input in project.dataInputs {
            // One that has its laps from the Logbook is another matter (`keep(runsOf:read:on:in:tracks:)`).
            guard let settings = input.dataSettings, !settings.followsLogbookLaps,
                let id = settings.logbookEntryID, let session = sessions[input.id],
                var entry = logbook.entry(id: id)
            else { continue }
            let lines = RunLines(settings)
            guard entry.runLines != lines else { continue }
            entry.readRuns(lines, of: session, among: logbook.entries())
            try? logbook.save(entry)
            changed = true
        }
        return changed
    }
}
