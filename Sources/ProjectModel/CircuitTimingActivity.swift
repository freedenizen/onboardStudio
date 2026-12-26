import Foundation
import TelemetryKit

/// Sessions being timed again for a circuit's line, or split again for its sectors, and what came of it (#934): what
/// the bar at the foot of the Logbook's list says.
public struct CircuitTimingActivity: Sendable, Equatable {
    public enum Work: Sendable, Equatable {
        case line
        case sectors
    }

    public var work: Work
    /// The circuit, with its configuration; empty for sessions of several.
    public var title: String
    /// `LogbookFilter.circuitKey` of the circuit whose line was moved; empty for sessions brought up to theirs.
    public var circuitKey = ""
    public var done = 0
    public var total: Int
    public var isReading = true
    public var bestsChanged = 0
    /// The personal best there before and after, where it is another.
    public var bestBefore: Double?
    public var bestNow: Double?
    /// Those that kept what they had, by why.
    public var missing = 0
    public var withoutLaps = 0
    public var notWritten = 0
    /// What could not be written of taking it back or putting it forward again; nothing else is said then.
    public var trouble: String?
    /// Whether trying that again can help.
    public var canTryAgain = false

    public init(_ work: Work, title: String, total: Int, done: Int = 0) {
        (self.work, self.title, self.total, self.done) = (work, title, total, done)
    }

    private var place: String { title.isEmpty ? "" : " at \(title)" }

    /// While it goes on: "Timing 3 of 5 sessions at Sonoma again…".
    public var line: String {
        let which = "\(min(done + 1, total)) of \(total) session\(total == 1 ? "" : "s")\(place)"
        return work == .line ? "Timing \(which) again…" : "Reading the sectors of \(which) again…"
    }

    /// Whether two lap times read the same: to the hundredth, as they are shown.
    static func areAlike(_ one: Double?, _ other: Double?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return TimeParsing.lapTimeString(one) == TimeParsing.lapTimeString(other)
    }

    private var isBestChanged: Bool { bestNow != nil && !Self.areAlike(bestBefore, bestNow) }

    /// Whether there is anything to say once it is over: a best lap that changed, or a session left as it was.
    public var hasSummary: Bool { bestsChanged > 0 || isBestChanged || missing + withoutLaps + notWritten > 0 }

    /// "5 sessions timed again. The best lap changed in 2, and your personal best at Sonoma is now 1:58.40 (was
    /// 1:59.00)."
    public var summary: String {
        func sessions(_ count: Int) -> String { "\(count) session\(count == 1 ? "" : "s")" }
        func kept(_ count: Int, _ one: String, _ more: String) -> String? {
            guard count > 0 else { return nil }
            let what = work == .line ? "laps" : "sectors"
            return "\(sessions(count)) kept \(count == 1 ? "its" : "their") \(what): \(count == 1 ? one : more)."
        }
        let timed = max(0, done - missing - withoutLaps - notWritten)
        var parts = ["\(sessions(timed)) \(work == .line ? "timed" : "split into the circuit's sectors") again."]
        var personal: String?
        if isBestChanged, let bestNow {
            personal =
                "our personal best\(place) is now \(TimeParsing.lapTimeString(bestNow))"
                + (bestBefore.map { " (was \(TimeParsing.lapTimeString($0)))" } ?? "")
        }
        if bestsChanged > 0 {
            let which = timed == 1 ? "Its best lap changed" : "The best lap changed in \(bestsChanged)"
            parts.append(which + (personal.map { ", and y\($0)" } ?? "") + ".")
        } else if let personal {
            parts.append("Y\(personal).")
        }
        parts += [
            kept(missing, "its file is not there", "their files are not there"),
            kept(
                withoutLaps, work == .line ? "the line gives it none" : "its file gives other laps now",
                work == .line ? "the line gives them none" : "their files give other laps now"),
            kept(notWritten, "it could not be written", "they could not be written"),
        ].compactMap(\.self)
        return parts.joined(separator: " ")
    }
}
