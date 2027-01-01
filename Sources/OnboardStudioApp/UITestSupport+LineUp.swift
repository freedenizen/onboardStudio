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
    /// `missing`: what of it is not where it was, until `putMissingClipBack`.
    @MainActor
    static func addClipOverTheBestLap(missing: MissingPart? = nil) {
        let model = LogbookModel.shared
        guard let file = fixture("test-3s.mp4"), let entry = model.entries.first else { return }
        Task {
            guard let session = await model.session(for: entry), let best = LapDeltas.sessionBest(in: session),
                var day = model.days.first(where: { $0.id == entry.trackDayID })
            else { return }
            let (path, chapters) =
                switch missing {
                case nil: (file.path, Array(repeating: file.path, count: 14))
                case .firstFile: (missingClip.path, Array(repeating: file.path, count: 14))
                case .middleFile: (file.path, [missingClip.path, file.path])
                }
            var clip = ClipRecord(
                path: path, byteCount: 1, fingerprint: "best-lap", chapterPaths: chapters, durationSeconds: 45,
                sessionID: entry.id, matchedBy: .byHand)
            clip.lineUpByHand(at: best.start - 1)
            day.clips = day.clips.filter { $0.sessionID != entry.id } + [clip]
            model.saveDay(day)
        }
    }

    /// What is missing of a clip: its first file, so all of it (#1016), or one in the middle, which has all but the first
    /// and the last three seconds (#1086).
    enum MissingPart { case firstFile, middleFile }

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
