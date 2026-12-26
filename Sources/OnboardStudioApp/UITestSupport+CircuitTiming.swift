import Foundation

// A circuit with no start/finish line, for J95 (#934).
extension UITestSupport {
    /// The fixture's drive at Thunderhill three times: as its logger counted the laps, and from two loggers that count
    /// none, each switched off early: as long as the first, one would be the same session read from another file.
    @MainActor static func addDayTimedByALine() {
        guard let fixture = fixture(".circuit/coaching-laps-at-circuit.csv"),
            let text = try? String(contentsOf: fixture, encoding: .utf8)
        else { return }
        let folder = FileManager.default.temporaryDirectory.appending(path: "line-day-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let phones = [("phone-a.csv", "00:02:41"), ("phone-b.csv", "00:02:31")].map { name, end in
            let url = folder.appending(path: name)
            try? lapless(text, until: end).write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [fixture] + phones)
    }

    /// `text` without the laps it counts, its rows up to the time `end`.
    private static func lapless(_ text: String, until end: String) -> String {
        var lap: Int?
        return text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
            guard !line.hasPrefix("# Lap") else { return false }
            return line.first?.isNumber != true || line.prefix(8) < end
        }
        .map { line in
            var cells = line.split(separator: ",", omittingEmptySubsequences: false)
            if line.hasPrefix("Time,") { lap = cells.firstIndex(of: "Lap") }
            if let lap, cells.count > lap { cells.remove(at: lap) }
            return cells.joined(separator: ",")
        }
        .joined(separator: "\n")
    }
}
