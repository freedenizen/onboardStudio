import ProjectModel
import SwiftUI

/// Line Up… in the Logbook window (#929): from a clip in a session's detail, the Session menu, the
/// checklist and Coaching, to the session's laps with the controls beside its picture.
extension LogbookWindow {
    func showRequestedLineUp() {
        guard let request = model.lineUpRequest else { return }
        // Asked for before the window had read the logbook, or for a session gone since.
        if model.entries.isEmpty { model.reload() }
        guard model.entries.contains(where: { $0.id == request.entry }) else {
            model.lineUpRequest = nil
            return
        }
        show(request.entry)
        view = .analysis
    }

    /// The same for how a session's other loggers are lined up (#936), which its detail lists.
    func showRequestedLoggers() {
        guard let session = model.loggersRequest else { return }
        model.loggersRequest = nil
        if model.entries.isEmpty { model.reload() }
        if model.entries.contains(where: { $0.id == session }) { show(session) }
    }

    /// The session's day, whose header has its clips.
    func showDay(of entry: LogbookEntry) {
        guard let day = entry.trackDayID.flatMap({ id in model.days.first { $0.id == id } }) else { return }
        scope = .day(id: day.id, title: day.label)
        view = .sessions
    }
}
