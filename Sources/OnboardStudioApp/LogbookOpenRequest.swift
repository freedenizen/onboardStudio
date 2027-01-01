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

/// Hands sessions to the editors that appear (New Video), each to one and in the order they were asked for. More than one
/// can be waiting: a session's files are looked for before its window is made, so two asked for in quick succession can
/// both be handed over before the first window appears, and the second took the first one's place (#1089).
@MainActor
final class PendingLogbookOpen {
    static let shared = PendingLogbookOpen()
    private var waiting: [LogbookOpenRequest] = []

    func add(_ request: LogbookOpenRequest) { waiting.append(request) }

    /// The one that has waited longest, which is then no longer waiting.
    func take() -> LogbookOpenRequest? { waiting.isEmpty ? nil : waiting.removeFirst() }
}
