import Foundation

// A circuit with no start/finish line, for J95 (#934).
extension UITestSupport {
    /// The fixture's drive at Thunderhill three times: as its logger counted the laps, and from two loggers that count
    /// none, each switched off early: as long as the first, one would be the same session read from another file. Those
    /// two were held up once, so which of their laps is the best, and how long it is, hangs on where the line is.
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

    /// An autocross whose logger recorded no gates, into the Logbook on its own (#1021).
    @MainActor static func addAutocrossWithoutGates() {
        LogbookModel.shared.trackDayRequest = TrackDayRequest(
            urls: [".runs/autocross-no-gates.vbo"].compactMap(fixture))
    }

    /// The time of a row, "00:01:06.40", of a car that lost two seconds over the four from 1:04 on. The laps
    /// by a line a tenth into the drive have one without it, and by one two fifths of a lap further on none that is
    /// as quick: the best is two seconds longer.
    private static func heldUp(_ time: Substring) -> Substring {
        let parts = time.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 3 else { return time }
        let seconds = parts[0] * 3600 + parts[1] * 60 + parts[2]
        let later = seconds + min(max(seconds - 64, 0), 4) / 2
        return Substring(
            String(
                format: "%02d:%02d:%05.2f", Int(later) / 3600, Int(later) / 60 % 60,
                later.truncatingRemainder(dividingBy: 60)))
    }

    /// `text` without the laps it counts, its rows up to the time `end`.
    private static func lapless(_ text: String, until end: String) -> String {
        var lap: Int?
        return text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
            guard !line.hasPrefix("# Lap") else { return false }
            return line.first?.isNumber != true || heldUp(line.prefix(11)).prefix(8) < end
        }
        .map { line in
            var cells = line.split(separator: ",", omittingEmptySubsequences: false)
            if line.hasPrefix("Time,") { lap = cells.firstIndex(of: "Lap") }
            if line.first?.isNumber == true { cells[0] = heldUp(cells[0]) }
            if let lap, cells.count > lap { cells.remove(at: lap) }
            return cells.joined(separator: ",")
        }
        .joined(separator: "\n")
    }
}
