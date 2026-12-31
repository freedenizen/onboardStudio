import Foundation
import ProjectModel
import TelemetryKit

extension UITestSupport {
    /// The three-second fixture clip on the logbook's first session, with nothing that lines it up:
    /// neither has a clock. Matched as if by one, so the Logbook does not try its sound and movement
    /// in the background, and the test finds the clip as it was left (#929).
    @MainActor
    static func addClipToFirstSession() {
        let model = LogbookModel.shared
        guard let file = fixture("test-3s.mp4"), let entry = model.entries.first,
            var day = model.days.first(where: { $0.id == entry.trackDayID })
        else { return }
        day.clips.append(
            ClipRecord(
                path: file.path, byteCount: 1, fingerprint: "line-up", durationSeconds: 3, sessionID: entry.id,
                matchedBy: .clock))
        model.saveDay(day)
    }

    /// A clip that has the whole best lap of the logbook's first session, in place of those it has (#934): the
    /// three-second fixture as its own chapters fifteen times, lined up by hand from a second before the lap.
    /// `isGone`: its file is not where it was (#1016), until `putMissingClipBack`.
    @MainActor
    static func addClipOverTheBestLap(isGone: Bool = false) {
        let model = LogbookModel.shared
        guard let file = fixture("test-3s.mp4"), let entry = model.entries.first else { return }
        Task {
            guard let session = await model.session(for: entry), let best = LapDeltas.sessionBest(in: session),
                var day = model.days.first(where: { $0.id == entry.trackDayID })
            else { return }
            let path = isGone ? missingClip.path : file.path
            var clip = ClipRecord(
                path: path, byteCount: 1, fingerprint: "best-lap",
                chapterPaths: Array(repeating: file.path, count: 14), durationSeconds: 45, sessionID: entry.id,
                matchedBy: .byHand)
            clip.lineUpByHand(at: best.start - 1)
            day.clips = day.clips.filter { $0.sessionID != entry.id } + [clip]
            model.saveDay(day)
        }
    }

    /// Where the missing clip's file was.
    private static var missingClip: URL {
        FileManager.default.temporaryDirectory
            .appending(path: "missing-clip-\(ProcessInfo.processInfo.processIdentifier)/gone.mp4")
    }

    /// The file of the same clip, where the Logbook has it: as a disk connected again.
    static func putMissingClipBack() {
        guard let file = fixture("test-3s.mp4") else { return }
        let folder = missingClip.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: file, to: missingClip)
    }
}
