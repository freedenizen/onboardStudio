import Foundation
import ProjectModel

/// What a new project is made of from the logbook (#394): the session's data file, the clips
/// that are its picture, a template to lay it out, and what to show once it is open.
struct LogbookOpenRequest {
    enum Then { case coaching, debrief }
    let entry: LogbookEntry
    var clips: [URL] = []
    var template: ProjectTemplate?
    var then: Then?
}

/// Hands a session to the next editor that appears (New Project).
@MainActor
final class PendingLogbookOpen {
    static let shared = PendingLogbookOpen()
    var request: LogbookOpenRequest?
}
