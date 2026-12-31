import Foundation

/// The last steps of `Project.migrateIfNeeded()`, apart from the others for the length of that file.
extension Project {
    /// Schema 21 onwards, a step at a time.
    mutating func migrateFromSchema21() {
        if schemaVersion < 22 {
            // 21 → 22 (#934): the line, the sectors and the turns of every data file were the project's own,
            // whatever its session had in the Logbook, and a lap of another session was the file's.
            onEveryDataInput { $0.followsLogbookLaps = false }
            schemaVersion = 22
        }
        if schemaVersion < 23 {
            // 22 → 23 (#935): the smoothing, the resampling and the calculated fields of every data file were the
            // project's own, positions and lap times with them, whatever its session had in the Logbook.
            // Not because its driver chose that, so whether it is to follow is asked, once.
            onEveryDataInput {
                ($0.followsLogbookProcessing, $0.processingDetached) = (false, false)
                $0.isProcessingUnanswered = true
            }
            schemaVersion = 23
        }
        if schemaVersion < 24 {
            // 23 → 24 (#936): where the file of a session's other logger sits was the project's own, however the two
            // were lined up in the Logbook. Not because its driver chose that, so whether it is to follow is asked, once.
            onEveryDataInput {
                ($0.followsLogbookLineUp, $0.logbookLineUp) = (false, nil)
                $0.isLineUpUnanswered = $0.isOtherLogger
            }
            schemaVersion = 24
        }
        if schemaVersion < 25 {
            // 24 → 25 (#1004): in a RaceChrono CSV of a session that was stopped and resumed, the lap being driven
            // at each stop ran on through the paddock to the next crossing of the line.
            onEveryDataInput { $0.legacyLapsAcrossStops = true }
            schemaVersion = 25
        }
        if schemaVersion < 26 {
            // 25 → 26 (#937): the traffic marks a video read its laps with were its own, in `coaching`, whatever was
            // marked on the session in the Logbook.
            onEveryDataInput { $0.legacyOwnTraffic = true }
            schemaVersion = 26
        }
    }
}
