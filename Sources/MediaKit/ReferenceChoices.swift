import Foundation
import ProjectModel

extension LogbookReferences {
    /// A row of the Logbook's part of the Coaching window's *Compared with* menu.
    public struct Choice: Equatable, Sendable {
        public var reference: CoachingSettings.Reference
        public var title: String
    }

    /// The rows for `candidates`, the sessions at the circuit: the personal best and the last visit first, then
    /// every one with its best lap. `own` is the session being coached, when the Logbook has it.
    ///
    /// `stored`, the reference in force, always has a row. It may be none of those (#934): a session's best where
    /// its lap was chosen by a number that a new timing took away, or in a video a lap by its number where the
    /// session's laps are now a line's. It then has one of its own that says what it is, and nothing is written
    /// for it. `entries` is the whole Logbook, as a session filed at another circuit since is no candidate; `nil`
    /// while it has not been read, when nothing can be said of a session that is not in it.
    public static func choices(
        among candidates: [LogbookEntry], for own: LogbookEntry?, stored: CoachingSettings.Reference,
        entries: [LogbookEntry]?, inVideo: Bool
    ) -> [Choice] {
        // `named` is the lap to say it by, where that is not "best lap".
        func choice(_ entry: LogbookEntry, lap: Int?, named: Int?, standing: String? = nil) -> Choice {
            let words = title(of: entry, lap: named, among: candidates)
            return Choice(
                reference: .logbook(entryID: entry.id, lap: lap),
                title: standing.map { "\($0) — \(words)" }
                    ?? [words, entry.car].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        // A video reads a session timed by a line with its file's laps, so there the number the Logbook gives the
        // best is neither kept nor said.
        func bestLap(_ entry: LogbookEntry) -> Int? { bestLapToKeep(of: entry, inVideo: inVideo) }
        var rows: [Choice] = []
        let best = Self.best(in: candidates, besides: own)
        if let best {
            let standing = best.standing == .personalBest ? "Personal best here" : "Next best here"
            rows.append(choice(best.entry, lap: nil, named: bestLap(best.entry), standing: standing))
        }
        if let last = lastVisit(in: candidates, before: own), last.id != best?.entry.id {
            rows.append(choice(last, lap: nil, named: bestLap(last), standing: "Last visit"))
        }
        for entry in candidates {
            let row = choice(entry, lap: bestLap(entry), named: bestLap(entry))
            // With no number it may be one of those above already.
            if !rows.contains(where: { $0.reference == row.reference }) { rows.append(row) }
        }
        guard case .logbook(let id, let lap) = stored, !rows.contains(where: { $0.reference == stored }) else {
            return rows
        }
        guard let entry = entries?.first(where: { $0.id == id }) else {
            let title = entries == nil ? "A session in the Logbook" : "A session no longer in the Logbook"
            return rows + [Choice(reference: stored, title: title)]
        }
        // Beside the session's other row.
        let place = rows.lastIndex { if case .logbook(id, _) = $0.reference { true } else { false } }
        rows.insert(choice(entry, lap: lap, named: lap), at: place.map { $0 + 1 } ?? rows.endIndex)
        return rows
    }

    /// "Sonoma, 23 Aug 2026, lap 4", or "…, best lap" with no `lap`.
    private static func title(of entry: LogbookEntry, lap: Int?, among candidates: [LogbookEntry]) -> String {
        if let lap { return phrase(for: entry, lap: lap, among: candidates) }
        var unnumbered = entry
        unnumbered.bestLapNumber = nil
        return phrase(for: unnumbered, lap: nil, among: candidates) + (entry.bestLapNumber == nil ? "" : ", best lap")
    }
}
