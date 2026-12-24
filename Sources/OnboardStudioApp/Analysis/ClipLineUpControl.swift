import Foundation
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Where Line Up… is asked to go: a session, and one of its clips when the driver chose one (#929).
struct ClipLineUpRequest: Equatable {
    let entry: UUID
    var clip: UUID?
}

/// Lining one of a session's clips up with its data in the Logbook's Analysis view (#929): which
/// clip, how long one of its frames is, and the match by sound and movement while it runs. Where
/// the clip is, is the Logbook's own: each press writes it there and is one step of its Undo.
@MainActor @Observable final class ClipLineUpControl {
    let entryID: UUID
    /// The clip chosen; the first there is something to line up on, until one is.
    private(set) var chosenClip: UUID?
    /// `nil` while the clip's file is being asked.
    private(set) var frameRate: ClipFrameRate?
    /// The match under way, with the fraction done when it is known.
    private(set) var matching: (clip: UUID, progress: Double?)?
    /// The laps shown have been chosen for where the clip is; until then the view shows its own.
    var hasSettled = false
    /// What the last match came to, and the line-up it left: once that has moved on, by a step or
    /// by Undo, the words are not about it any more.
    private struct Note {
        var text: String
        var clip: UUID
        var lineUp: ClipRecord.LineUp?
    }
    private var note: Note?
    @ObservationIgnored private var task: Task<Void, Never>?

    init(entryID: UUID, clip: UUID?) {
        self.entryID = entryID
        chosenClip = clip
    }

    var entry: LogbookEntry? { LogbookModel.shared.entry(id: entryID) }
    var clips: [ClipRecord] { entry.map { LogbookModel.shared.clips(of: $0) } ?? [] }
    var clip: ClipRecord? {
        guard let entry else { return nil }
        let clips = clips
        return clips.first { $0.id == chosenClip } ?? clips.first { !$0.isRecording(of: entry) } ?? clips.first
    }

    func choose(_ id: UUID) {
        guard id != clip?.id else { return }
        stopMatching()
        chosenClip = id
        hasSettled = false
    }

    /// Asks the clip's file how many frames a second it has, off the main thread.
    func readFrameRate() async {
        guard let clip else { return }
        frameRate = nil
        let read = await Task.detached(priority: .userInitiated) { await ClipFrameRate.read(of: clip) }.value
        if self.clip?.id == clip.id { frameRate = read }
    }

    var noteText: String? {
        guard let note, let clip, note.clip == clip.id, note.lineUp == clip.lineUp else { return nil }
        return note.text
    }

    // MARK: - The edits

    func move(_ step: LineUpStep, _ way: LineUpStep.Direction, in session: TelemetrySession, undo: UndoManager?) {
        guard let clip, let seconds = step.seconds(way, frameRate: frameRate?.framesPerSecond) else { return }
        LogbookModel.shared.nudgeLineUp(ofClip: clip.id, by: seconds, in: session, undo: undo)
    }

    func placeAtStart(of session: TelemetrySession, undo: UndoManager?) {
        guard let clip, let start = ClipRecord.startOfSession(session) else { return }
        LogbookModel.shared.setLineUp(ofClip: clip.id, to: start, undo: undo)
    }

    func clear(undo: UndoManager?) {
        guard let clip else { return }
        LogbookModel.shared.clearLineUp(ofClip: clip.id, undo: undo)
    }

    /// Matches the clip's sound and movement with the session, as the driver asked. What it finds is
    /// kept as set by hand: worked out from the clip alone, it would give way to the camera's clock,
    /// which the driver has just asked to be put aside.
    func match(in session: TelemetrySession, undo: UndoManager?) {
        guard matching == nil, let clip else { return }
        let id = clip.id
        note = nil
        matching = (id, nil)
        task = Task { [weak self] in
            let report: @Sendable (Double) -> Void = { fraction in
                Task { @MainActor in self?.report(fraction, for: id) }
            }
            let work = Task.detached(priority: .userInitiated) {
                try await ClipPlacing.match(clip, session, progress: report)
            }
            let outcome = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            guard let self, !Task.isCancelled else { return }
            matching = nil
            if let outcome { finish(outcome, clip: id, undo: undo) }
        }
    }

    func stopMatching() {
        task?.cancel()
        task = nil
        matching = nil
    }

    private func finish(_ outcome: ClipPlacing.Outcome, clip id: UUID, undo: UndoManager?) {
        // Given to another session while it was being matched with this one.
        guard clip?.id == id else { return }
        let words: String
        switch outcome {
        case .placed(let place):
            LogbookModel.shared.setLineUp(ofClip: id, to: place.sessionTime, undo: undo)
            words = place.matchSentence ?? ""
        case .noMatch:
            words = "The clip's sound and movement do not match this session. Line it up with the steps."
        case .fileMissing:
            words = "The clip could not be found where it was. Put the file back, then try again."
        }
        note = Note(text: words, clip: id, lineUp: clip?.lineUp)
        AccessibilityNotification.Announcement(words).post()
    }

    /// The fraction done, by whole percent: the picture is read frame by frame.
    private func report(_ fraction: Double, for id: UUID) {
        guard let shown = matching, shown.clip == id, abs(fraction - (shown.progress ?? -1)) >= 0.01 else { return }
        matching = (id, min(1, max(0, fraction)))
    }
}

extension LogbookModel {
    /// Line Up… from anywhere: the Logbook window goes to the session's laps and starts there.
    func lineUp(_ entry: LogbookEntry, clip: ClipRecord? = nil) {
        lineUpRequest = ClipLineUpRequest(entry: entry.id, clip: clip?.id)
    }
}
