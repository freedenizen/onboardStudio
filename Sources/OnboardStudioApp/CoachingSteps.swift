import Foundation
import ProjectModel

/// What the Coaching window's Undo holds of the choices made for its sessions (#937): the lap, the comparison, the marks.
///
/// They can be changed from outside the window too: by a video that saves its marks to the session, by that taken back
/// in the Logbook, by laps timed again. A step from before would then have nothing to take back that is still there, so
/// the session's steps go, and Edit ▸ Undo does not name one that does nothing.
@MainActor final class CoachingSteps {
    /// What the steps of one session are registered with, so that they can be dropped alone.
    private final class Session {
        /// As the window left them.
        var choices: CoachingSettings?
        var laps: LogbookEntry.LapsRead
        let undos = NSHashTable<UndoManager>.weakObjects()

        init(choices: CoachingSettings?, laps: LogbookEntry.LapsRead) { (self.choices, self.laps) = (choices, laps) }
    }

    private var sessions: [UUID: Session] = [:]

    /// The window is about to have `entry` keep these: no change from outside.
    func expect(_ choices: CoachingSettings?, on entry: LogbookEntry) {
        let laps = LogbookEntry.LapsRead(entry)
        let session = sessions[entry.id] ?? Session(choices: choices, laps: laps)
        (session.choices, session.laps) = (choices, laps)
        sessions[entry.id] = session
    }

    /// A step of `undo` that takes back what `expect` said.
    func record(_ name: String, of id: UUID, undo: UndoManager, takeBack: @escaping @MainActor () -> Void) {
        guard let session = sessions[id] else { return }
        session.undos.add(undo)
        undo.registerUndo(withTarget: session) { _ in MainActor.assumeIsolated { takeBack() } }
        undo.setActionName(name)
    }

    /// Drops the steps of each session that is not as the window left it, `entry` giving it as it is now.
    func dropOvertaken(_ entry: (UUID) -> LogbookEntry?) {
        for (id, session) in sessions {
            if let now = entry(id), now.coaching == session.choices, now.isTimed(as: session.laps) { continue }
            for undo in session.undos.allObjects { undo.removeAllActions(withTarget: session) }
            sessions[id] = nil
            // Nobody is told of steps dropped, and Edit ▸ Undo may have been named for them.
            UndoMenuState.shared.scheduleRefresh()
        }
    }
}
