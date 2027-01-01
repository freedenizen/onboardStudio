import Foundation
import MediaKit
import ProjectModel

/// What a new project is made of from the logbook (#394): the session's data file, the clips
/// that are its picture, a template to lay it out, and what to show once it is open.
struct LogbookOpenRequest {
    enum Then { case coaching, debrief }
    /// A clip of the session, with those of its files that are there, each at its own moment.
    struct Clip {
        let record: ClipRecord
        let recording: PlacedRecording
    }
    let entry: LogbookEntry
    var clips: [Clip] = []
    /// What of the session's clips is not in `clips`, for the status line (#1089).
    var leftOut: [String] = []
    var template: ProjectTemplate?
    var then: Then?
}

/// Hands a session to the next editor that appears (New Video).
@MainActor
final class PendingLogbookOpen {
    static let shared = PendingLogbookOpen()
    var request: LogbookOpenRequest?
}
