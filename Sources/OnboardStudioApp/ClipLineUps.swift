import Foundation
import MediaKit
import Observation
import ProjectModel
import TelemetryKit

/// Lining up, in the background, the clips matched to a session other than by the clocks — given
/// by hand (#751), or added to a day their clock did not say (#757) — whose camera clock does not
/// put them in it: when the clip is given to the session, and whenever Coaching, the
/// Analysis picture or Find Traffic in Clips meets one that has not been lined up yet. The result
/// is kept with the clip in the track day, so it is worked out once; what could not be lined up is
/// remembered until the app quits, so it is not tried again on every corner.
@MainActor @Observable
final class ClipLineUps {
    static let shared = ClipLineUps()

    enum State: Equatable {
        /// Being lined up; the fraction done when it is known.
        case working(progress: Double?)
        case failed(Failure)

        /// As what says why there is no picture has it.
        var standing: MissingPicture.LineUp {
            switch self {
            case .working: .working
            case .failed(.noMatch): .noMatch
            case .failed(.fileMissing): .fileMissing
            }
        }
    }

    enum Failure: Equatable {
        case noMatch, fileMissing

        /// What happened and what the driver can do, in a sentence or two.
        var explanation: String {
            switch self {
            case .noMatch:
                "The clip given to this session could not be lined up with it from its sound and movement, so "
                    + "it is not shown here. To see it, choose Line Up… and move it into place."
            case .fileMissing:
                "The clip given to this session could not be found where it was. Put the file back, then try again."
            }
        }
    }

    /// Each clip being lined up or that could not be, by clip id, with the session it is for.
    private(set) var states: [UUID: (session: UUID, state: State)] = [:]
    /// Counts each line-up that ended, by session, so what shows that session's video looks again.
    private(set) var finished: [UUID: Int] = [:]
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    /// How the session's clips are getting on: a line-up under way first, then one that failed.
    func state(ofSession id: UUID) -> State? {
        let mine = states.values.filter { $0.session == id }.map(\.state)
        return mine.first { if case .working = $0 { true } else { false } } ?? mine.first
    }

    /// The session's clip that its sound and movement could not line up, the first of several: the one
    /// Line Up… is offered for (#929).
    func unmatchedClip(of entry: LogbookEntry) -> ClipRecord? {
        LogbookModel.shared.clips(of: entry).first { states[$0.id]?.state == .failed(.noMatch) }
    }

    /// Lines up each of `entry`'s clips that needs it and is not under way or known to fail.
    /// `session` is the entry's as read, when the caller has it.
    func lineUpIfNeeded(_ entry: LogbookEntry, session: TelemetrySession? = nil) {
        let clips = LogbookModel.shared.clips(of: entry).filter { $0.isMatchedWithoutClock && states[$0.id] == nil }
        guard !clips.isEmpty else { return }
        if let session {
            // At once, so what asked sees the line-up under way rather than no video.
            for clip in clips where clip.needsLineUp(inSession: entry.id, session) {
                start(clip, entry: entry.id, session: session)
            }
            return
        }
        Task {
            guard let read = await LogbookModel.shared.session(for: entry) else { return }
            for clip in clips where clip.needsLineUp(inSession: entry.id, read) && states[clip.id] == nil {
                start(clip, entry: entry.id, session: read)
            }
        }
    }

    /// Tries again the clips of the session that could not be lined up.
    func retry(_ entry: LogbookEntry) {
        for (id, value) in states where value.session == entry.id {
            if case .failed = value.state { states[id] = nil }
        }
        lineUpIfNeeded(entry)
    }

    /// Stops lining up `clipID` and forgets how it went: the clip has gone to another session.
    func forget(_ clipID: UUID) {
        tasks[clipID]?.cancel()
        tasks[clipID] = nil
        if let session = states.removeValue(forKey: clipID)?.session { finished[session, default: 0] += 1 }
    }

    /// The clips of a change of the Logbook that moved them (#928): a line-up under way for one is
    /// for where it was, and what shows its session's picture looks again.
    func placedAnew(_ clips: [UUID: Set<UUID>]) {
        for (clipID, sessions) in clips {
            forget(clipID)
            for session in sessions { finished[session, default: 0] += 1 }
        }
    }

    /// The sessions with a clip whose time was read again to the fraction of a second (#971): what
    /// shows their picture looks again. A line-up under way is of the video, and goes on.
    func timesReadAgain(ofSessions sessions: Set<UUID>) {
        for session in sessions { finished[session, default: 0] += 1 }
    }

    private func start(_ clip: ClipRecord, entry: UUID, session: TelemetrySession) {
        states[clip.id] = (entry, .working(progress: nil))
        tasks[clip.id] = Task {
            let progress: @Sendable (Double) -> Void = { fraction in
                Task { @MainActor in self.report(fraction, for: clip.id) }
            }
            do {
                let outcome = try await Task.detached(priority: .utility) {
                    try await ClipPlacing.place(clip, inSession: entry, session, progress: progress)
                }.value
                guard tasks[clip.id] != nil else { return }
                switch outcome {
                case .placed(let place):
                    if let lineUp = place.lineUpToKeep(withSession: entry) {
                        LogbookModel.shared.keepLineUp(lineUp, ofClip: clip.id)
                        states[clip.id] = nil
                    } else {
                        // Not expected: a clip the clocks or the driver place is not lined up here.
                        // Remembered as not lined up, or what shows it would ask again without end.
                        states[clip.id] = (entry, .failed(.noMatch))
                    }
                case .noMatch: states[clip.id] = (entry, .failed(.noMatch))
                case .fileMissing: states[clip.id] = (entry, .failed(.fileMissing))
                }
            } catch {
                // Cancelled: `forget` has already taken it off.
                return
            }
            tasks[clip.id] = nil
            finished[entry, default: 0] += 1
        }
    }

    /// The fraction done, by whole percent: the picture is read frame by frame.
    private func report(_ fraction: Double, for clipID: UUID) {
        guard let value = states[clipID], case .working(let shown) = value.state,
            shown.map({ abs(fraction - $0) >= 0.01 || (fraction >= 1 && $0 < 1) }) ?? true
        else { return }
        states[clipID] = (value.session, .working(progress: min(1, max(0, fraction))))
    }
}

extension LogbookModel {
    /// The session's clips that something puts on its clock, each with the session second it
    /// starts at (`ClipRecord.start(inSession:_:)`), in that order. A clip given by hand that has
    /// not been lined up yet is started on its way (#751).
    func placedClips(of entry: LogbookEntry, session: TelemetrySession) -> [(clip: ClipRecord, start: Double)] {
        ClipLineUps.shared.lineUpIfNeeded(entry, session: session)
        return clips(of: entry).compactMap { clip in clip.start(inSession: entry.id, session).map { (clip, $0) } }
            .sorted { $0.start < $1.start }
    }

    /// Keeps where a clip given by hand was lined up with its session (#751), with no step of
    /// Undo: it is worked out, not an edit, and Undo of the assignment takes it away with the day
    /// as it was. Left alone when the clip has gone to another session since.
    func keepLineUp(_ lineUp: ClipRecord.LineUp, ofClip clipID: UUID) {
        let logbook = AppLogbook.shared
        guard (try? logbook.keepLineUp(lineUp, ofClip: clipID)) == true,
            let shown = days.first(where: { $0.clips.contains { $0.id == clipID } }),
            let day = logbook.day(id: shown.id)
        else { return }
        replaceDay(with: day)
    }

    // MARK: - By hand (#928)

    /// Lines a clip up with its session by hand: `sessionTime` is the session's own second at the
    /// recording's first frame. It beats the camera's clock from then on.
    func setLineUp(ofClip clipID: UUID, to sessionTime: Double, undo: UndoManager?) {
        editLineUp(ofClip: clipID, LogbookEditName.settingLineUp, undo: undo) {
            try $0.setLineUp(ofClip: clipID, to: sessionTime)
        }
    }

    /// Moves a clip later on its session's clock by `seconds`, or earlier, from wherever it is now.
    /// `session` is its session as read.
    func nudgeLineUp(ofClip clipID: UUID, by seconds: Double, in session: TelemetrySession, undo: UndoManager?) {
        editLineUp(ofClip: clipID, LogbookEditName.nudgingLineUp, undo: undo) {
            try $0.nudgeLineUp(ofClip: clipID, by: seconds, in: session)
        }
    }

    /// Takes a line-up set by hand away: the clock places the clip again, or its picture does.
    func clearLineUp(ofClip clipID: UUID, undo: UndoManager?) {
        editLineUp(ofClip: clipID, LogbookEditName.clearingLineUp, undo: undo) { try $0.clearLineUp(ofClip: clipID) }
    }

    private func editLineUp(
        ofClip clipID: UUID, _ name: String, undo: UndoManager?, _ body: (Logbook) throws -> Bool
    ) {
        var changed = false
        edit(name, undo: undo) { changed = try body($0) }
        guard changed, let clip = days.flatMap(\.clips).first(where: { $0.id == clipID }) else { return }
        ClipLineUps.shared.placedAnew([clipID: Set([clip.sessionID].compactMap(\.self))])
    }
}
