import Foundation
import ProjectModel

extension UITestSupport {
    /// The coaching fixture cut after its second lap, onto the day a second visit goes on (#760).
    @MainActor
    static func addShortVisit(to editor: EditorModel?) {
        guard let fixture = fixture("coaching-laps.csv"), let text = try? String(contentsOf: fixture, encoding: .utf8)
        else { return }
        let folder = FileManager.default.temporaryDirectory.appending(path: "short-visit-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "coaching-laps.csv")
        // Rows to part-way round lap 3, and no word of the laps after the second.
        let kept = text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
            if line.hasPrefix("# Lap 3") || line.hasPrefix("# Lap 4") { return false }
            guard let first = line.first, first.isNumber else { return true }
            return line.prefix(8) < "00:01:45"
        }
        try? kept.joined(separator: "\n").write(to: copy, atomically: true, encoding: .utf8)
        let day = secondVisitDay()
        if let editor {
            editor.trackDayRequest = TrackDayRequest(urls: [copy], day: day)
        } else {
            LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [copy], day: day)
        }
    }
}
