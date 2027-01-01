import Foundation
import TelemetryKit

/// The runs a session has, which of them have no time that counts, and the best: what the Logbook's sheet says of a
/// start and a finish before they are kept (#1021), as `TimedLaps` is for a line.
public struct TimedRuns: Hashable, Sendable {
    /// All of them, finished or not.
    public var count: Int
    /// The numbers of those that never reached the finish, or that the driver says went off course.
    public var unfinished: [Int]
    /// How many reached the finish, those the driver says went off course with them: with none there is nothing to keep.
    public var finished: Int
    /// The quickest that counts, its cones with it: the one the Logbook calls the best.
    public var best: Double?
    public var bestNumber: Int?

    public init(
        count: Int = 0, unfinished: [Int] = [], finished: Int? = nil, best: Double? = nil, bestNumber: Int? = nil
    ) {
        (self.count, self.unfinished, self.best, self.bestNumber) = (count, unfinished, best, bestNumber)
        self.finished = finished ?? count - unfinished.count
    }

    public init(of runs: [LogbookEntry.LapRecord], perCone: Double) {
        let times = runs.compactMap { run in run.officialSeconds(perCone: perCone).map { (run.number, $0) } }
        let best = times.min { $0.1 < $1.1 }
        self.init(
            count: runs.count, unfinished: runs.filter(\.isDNF).map(\.number),
            finished: runs.count(where: \.isComplete), best: best?.1, bestNumber: best?.0)
    }

    /// "3 runs, best 0:52.00", and "3 runs, none finished" where there is no time at all.
    public var words: String {
        guard count >= 1 else { return "No runs" }
        return Self.counted(count) + (best.map { ", best \(TimeParsing.lapTimeString($0))" } ?? ", none finished")
    }

    /// "Run 3 is a DNF."; `nil` where every run is finished.
    public var unfinishedWords: String? {
        guard let last = unfinished.last else { return nil }
        guard unfinished.count > 1 else { return "Run \(last) is a DNF." }
        return "Runs \(unfinished.dropLast().map(String.init).joined(separator: ", ")) and \(last) are DNFs."
    }

    static func counted(_ count: Int) -> String { count == 1 ? "1 run" : "\(count) runs" }
}

/// What a session's times are of, and how many: its laps, or the runs of a course.
public enum SessionTimes: Hashable, Sendable {
    case laps(TimedLaps)
    case runs(TimedRuns)

    /// Those the Logbook lists.
    public init(of entry: LogbookEntry) {
        self = entry.isRuns ? .runs(TimedRuns(of: entry.laps, perCone: entry.perCone)) : .laps(TimedLaps(of: entry))
    }

    /// "18 laps, best 1:58.40", "3 runs, best 0:52.00".
    public var words: String {
        switch self {
        case .laps(let laps): laps.words
        case .runs(let runs): runs.words
        }
    }

    /// What becomes of them: "3 → 4 runs, best 0:52.00 as before", "4 laps, best 1:10.00 → 3 runs, best 0:52.00".
    public func words(changingTo new: SessionTimes) -> String {
        switch (self, new) {
        case (.laps(let old), .laps(let now)): return old.words(changingTo: now)
        case (.runs(let old), .runs(let now)):
            guard let before = old.best, let after = now.best else { break }
            let (was, best) = (TimeParsing.lapTimeString(before), TimeParsing.lapTimeString(after))
            let runs = old.count == now.count ? "" : "\(old.count) → "
            return runs + TimedRuns.counted(now.count)
                + (was == best ? ", best \(best) as before" : ", best \(was) → \(best)")
        default: break
        }
        return "\(words) → \(new.words.prefix(1).lowercased() + new.words.dropFirst())"
    }
}

extension LogbookEntry {
    /// The runs of `now`, its file read between another start and finish, as it lists them, with the cones and the
    /// off-courses the driver gave it. A run has those of the one it was in `was`, by when it was driven: with the start
    /// moved, run 2 may be run 3. `was` is `nil` for a session that was in laps, which has none.
    public func runs(of now: TelemetrySession, was: TelemetrySession?) -> [LapRecord] {
        let said = Dictionary(laps.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        return now.laps.listed.map { run in
            let same = was?.laps.listed.first { before in
                before.start < run.end ?? .infinity && run.start < before.end ?? .infinity
            }
            let kept = same.flatMap { said[$0.number] }
            return LapRecord(
                number: run.number, seconds: run.duration, isComplete: run.isComplete, cones: kept?.cones ?? 0,
                offCourse: kept?.offCourse ?? false)
        }
    }
}
