import Foundation
import ProjectModel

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
}
