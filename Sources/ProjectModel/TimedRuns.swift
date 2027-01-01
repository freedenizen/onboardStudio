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
    /// What the driver gave the session's runs that none of these has: said before the lines are kept.
    public var lost = RunPenalties()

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

/// The cones and the off-courses the driver gave runs.
public struct RunPenalties: Hashable, Sendable {
    public var cones: Int
    public var offCourse: Int

    public init(cones: Int = 0, offCourse: Int = 0) { (self.cones, self.offCourse) = (cones, offCourse) }

    init(of runs: [LogbookEntry.LapRecord]) {
        self.init(cones: runs.reduce(0) { $0 + $1.cones }, offCourse: runs.count(where: \.offCourse))
    }

    /// "2 cones and 1 DNF you gave would be lost."; `nil` where there is none.
    public var wordsOnceLost: String? {
        let cones = cones == 0 ? nil : cones == 1 ? "1 cone" : "\(cones) cones"
        let marks = offCourse == 0 ? nil : offCourse == 1 ? "1 DNF" : "\(offCourse) DNFs"
        let parts = [cones, marks].compactMap(\.self)
        return parts.isEmpty ? nil : "\(parts.joined(separator: " and ")) you gave would be lost."
    }
}

extension LogbookEntry {
    /// What the driver gave its runs; none for a session in laps.
    public var penalties: RunPenalties { isRuns ? RunPenalties(of: laps) : RunPenalties() }

    /// The runs of `now`, its file read between another start and finish, as it lists them, with the cones and the
    /// off-courses the driver gave it. Each goes to the run that has most of the one it was given to in `was`, by when
    /// that was driven: with the start moved, run 2 may be run 3. `lost` is those whose run is gone. `was` is `nil` for a
    /// session that was in laps, which has none.
    public func runs(of now: TelemetrySession, was: TelemetrySession?) -> (runs: [LapRecord], lost: RunPenalties) {
        let listed = now.laps.listed
        var runs = listed.map { run in
            LapRecord(number: run.number, seconds: run.duration, isComplete: run.isComplete)
        }
        guard isRuns, let was else { return (runs, RunPenalties()) }
        func overlap(_ one: Lap, _ other: Lap) -> Double {
            min(one.end ?? .infinity, other.end ?? .infinity) - max(one.start, other.start)
        }
        let before = Dictionary(was.laps.listed.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        var lost: [LapRecord] = []
        for given in laps where given.cones > 0 || given.offCourse {
            guard let old = before[given.number],
                let index = listed.indices.max(by: { overlap(listed[$0], old) < overlap(listed[$1], old) }),
                overlap(listed[index], old) > 0
            else {
                lost.append(given)
                continue
            }
            runs[index].cones += given.cones
            runs[index].offCourse = runs[index].offCourse || given.offCourse
        }
        return (runs, RunPenalties(of: lost))
    }
}
