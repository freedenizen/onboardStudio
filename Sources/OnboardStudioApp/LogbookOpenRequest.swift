import Foundation
import ProjectModel

/// What a new project is made of from the logbook (#394): the session's data file, the clips
/// that are its picture, a template to lay it out, and what to show once it is open.
struct LogbookOpenRequest {
    enum Then { case coaching, debrief }
    /// A clip of the session, with those of its files that are there, chapters after their first.
    struct Clip {
        let record: ClipRecord
        let files: [URL]
    }
    let entry: LogbookEntry
    var clips: [Clip] = []
    var template: ProjectTemplate?
    var then: Then?
}

/// Hands a session to the next editor that appears (New Video).
@MainActor
final class PendingLogbookOpen {
    static let shared = PendingLogbookOpen()
    var request: LogbookOpenRequest?
}
