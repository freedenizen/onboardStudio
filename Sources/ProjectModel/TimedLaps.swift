import Foundation
import TelemetryKit

/// How many laps a session has and the best of them: what the sheet says of a line before it is kept (#934).
public struct TimedLaps: Hashable, Sendable {
    /// Whole laps.
    public var count: Int
    public var best: Double?

    public init(count: Int = 0, best: Double? = nil) {
        (self.count, self.best) = (count, best)
    }

    /// Those of `session`, the laps left out not counting for the best.
    public init(of session: TelemetrySession) {
        let stats = SessionStats(session: session)
        self.init(count: stats.completeLaps, best: stats.bestLap?.seconds)
    }

    /// Those the Logbook lists.
    public init(of entry: LogbookEntry) { self.init(count: entry.completeLapCount, best: entry.bestLap) }

    /// None is whole.
    public var isEmpty: Bool { count < 1 }

    /// "18 laps, best 1:58.4".
    public var words: String {
        guard !isEmpty else { return "No whole laps" }
        let laps = count == 1 ? "1 lap" : "\(count) laps"
        return best.map { "\(laps), best \(TimeParsing.lapTimeString($0))" } ?? laps
    }

    /// What becomes of them: "17 laps → 18, best 1:59.0 → 1:58.4", only what changes.
    public func words(changingTo new: TimedLaps) -> String {
        guard !isEmpty, !new.isEmpty else { return "\(words) → \(new.words.lowercasedFirst)" }
        let (old, now) = (best.map { TimeParsing.lapTimeString($0) }, new.best.map { TimeParsing.lapTimeString($0) })
        let laps = count == new.count ? (count == 1 ? "1 lap" : "\(count) laps") : "\(count) → \(new.count) laps"
        guard let old, let now else { return laps }
        return laps + (old == now ? ", best \(now) as before" : ", best \(old) → \(now)")
    }
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

extension SessionTiming {
    /// What timed the laps, for the session's row (#934): "The circuit's line (Sonoma — Club Course)".
    /// `circuit` is what the circuit is called, without its configuration.
    public func words(circuit: String) -> String {
        switch source {
        case .file: "The file's laps"
        case .circuit: "The circuit's line (\(CircuitKey.title(circuit, configuration: configuration)))"
        case .own: "A line of its own"
        }
    }

    /// What a choice is called where it is made.
    public static func title(of source: Source) -> String {
        switch source {
        case .file: "The File's Laps"
        case .circuit: "The Circuit's Line"
        case .own: "A Line of Its Own"
        }
    }
}

extension LogbookEntry {
    /// Its laps are timed by its circuit's line, or may be: nothing is noted of what timed them.
    public var mayBeTimedByItsCircuit: Bool {
        !isRuns && !laps.isEmpty && (lapTiming.map { $0.source == .circuit } ?? true)
    }

    /// Whether it is timed as `other` was: what was read of its file then has the laps it lists now. One that
    /// was noted meanwhile to be timed as it always was is.
    public func isTimed(as other: LapsRead) -> Bool {
        lapTiming == other.timing
            || ((lapTiming == nil || other.timing == nil) && LapsRead(self).seconds == other.seconds)
    }

    /// Whether its laps are those `other` had, whatever sectors either is split into.
    public func hasSameLaps(as other: LapsRead) -> Bool {
        guard let lapTiming, let timing = other.timing else { return LapsRead(self).seconds == other.seconds }
        return lapTiming.timesAs(timing)
    }

    /// What a reading of its file gives laps by, and the laps it had.
    public struct LapsRead: Hashable, Sendable {
        var timing: SessionTiming?
        var seconds: [Double?]

        public init(_ entry: LogbookEntry) {
            timing = entry.lapTiming
            seconds = entry.laps.map(\.seconds)
        }
    }

    /// This entry as an edit has it, with everything read from its file as it is on `latest`: the edit is of what
    /// the driver writes, and the window that made it may have held the entry since before its laps were timed
    /// another way (#934).
    public func keepingReading(of latest: LogbookEntry) -> LogbookEntry {
        // Between the same lines a run's cones and its course are the edit's.
        guard latest.id == id, !isRuns || runLines != latest.runLines else { return self }
        var entry = takingLaps(from: latest)
        entry.lapMarks = latest.lapMarks
        return entry
    }

    /// Forgets the laps the Coaching window was left on, which are kept by number: timed another way, lap 7 is
    /// another lap.
    public mutating func forgetCoachedLaps() {
        coaching?.lap = nil
        if case .lap = coaching?.reference { coaching?.reference = .sessionBest }
    }

    /// Has a reference to one lap of session `id`, kept by its number, be to the best of that session.
    mutating func forgetLap(ofSession id: UUID) {
        guard case .logbook(let session, _?) = coaching?.reference, session == id else { return }
        coaching?.reference = .logbook(entryID: id, lap: nil)
    }

    /// What timed the laps, for the session's row, `search` being how far finding that out has come for one of an
    /// earlier build.
    public func timingWords(search: TimingSearch) -> String {
        if isRuns { return "A start and a finish of its own" }
        if let lapTiming { return lapTiming.words(circuit: title) }
        return laps.isEmpty ? "Nothing yet" : search.words
    }
}

/// Finding out what timed a session of an earlier build, which did not note it (#934).
public enum TimingSearch: Sendable {
    case underWay
    case fileMissing
    /// Its file is there, and no line there is now gives its laps.
    case foundNothing

    /// Whether it is to be found out for `entry` now, `last` being what came of it before: once, and again where
    /// the file was missing and is there now. Looks for the file, so not for the main actor.
    public static func isDue(for entry: LogbookEntry, after last: TimingSearch?) -> Bool {
        guard entry.lapTiming == nil, !entry.isRuns, !entry.laps.isEmpty else { return false }
        return switch last {
        case nil: true
        case .fileMissing: entry.resolveFile(mounting: false) != nil
        case .underWay, .foundNothing: false
        }
    }

    var words: String {
        switch self {
        case .underWay: "Being found out…"
        case .fileMissing: "Not known: its data file is not where the Logbook has it"
        case .foundNothing: "Not known: an earlier version did not note it"
        }
    }
}

extension Logbook {
    /// Session `id` is timed another way: the other sessions coached against a lap of it by its number are
    /// coached against its best (#934). Returns them as they were.
    public func forgetLaps(ofSession id: UUID) throws -> [LogbookEntry] {
        try entries().filter { entry in
            var changed = entry
            changed.forgetLap(ofSession: id)
            guard entry.id != id, changed != entry else { return false }
            try save(changed, keepingModified: true)
            return true
        }
    }
}

extension SectorSpec {
    /// How a lap is split, in a few words (#934): "3, of equal length". Of gates only how many there are: one that a
    /// lap does not cross, or that is on the start/finish line, makes no sector, and which do is for the lap to say.
    public var words: String {
        switch mode {
        case .equalDistance: count > 1 ? "\(count), of equal length" : "None"
        case .cornerAware: count > 1 ? "\(count), divided on the straights" : "None"
        case .manual:
            lines.isEmpty ? "None" : lines.count == 1 ? "By a gate" : "By \(lines.count) gates"
        }
    }
}
