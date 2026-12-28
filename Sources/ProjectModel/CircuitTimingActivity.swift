import Foundation
import TelemetryKit

/// Sessions being timed again for a circuit's line, or split again for its sectors, and what came of it (#934): what
/// the bar at the foot of the Logbook's list says.
public struct CircuitTimingActivity: Sendable, Equatable {
    public enum Work: Sendable, Equatable {
        case line
        case sectors
        /// Some timed again, and others only split again.
        case both
    }

    /// A change made from a video, whose window says how far it has come as well.
    public struct Origin: Sendable, Equatable {
        public var id: UUID
        /// "Saved the start/finish and sectors of Sonoma from a video."
        public var words: String

        public init(id: UUID = UUID(), words: String) { (self.id, self.words) = (id, words) }
    }

    public var work: Work
    /// `nil` for a change made in the Logbook.
    public var origin: Origin?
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

    /// Whether it is a step that can be undone: not sessions brought up to what an Undo left the circuit with.
    public var canUndo = true

    public init(_ work: Work, title: String, total: Int, done: Int = 0) {
        (self.work, self.title, self.total, self.done) = (work, title, total, done)
    }

    private var place: String { title.isEmpty ? "" : " at \(title)" }

    /// While it goes on: "Timing 3 of 5 sessions at Sonoma again…".
    public var line: String {
        let which = "\(min(done + 1, total)) of \(total) session\(total == 1 ? "" : "s")\(place)"
        return switch work {
        case .line: "Timing \(which) again…"
        case .sectors: "Reading the sectors of \(which) again…"
        case .both: "Reading \(which) again…"
        }
    }

    /// Whether two lap times read the same: to the hundredth, as they are shown.
    static func areAlike(_ one: Double?, _ other: Double?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return TimeParsing.lapTimeString(one) == TimeParsing.lapTimeString(other)
    }

    private var isBestChanged: Bool { bestNow != nil && !Self.areAlike(bestBefore, bestNow) }

    /// Whether there is anything to say once it is over: a best lap that changed, or a session left as it was; and that
    /// a video changed the circuit, which nothing in the Logbook's window showed.
    public var hasSummary: Bool {
        origin != nil || bestsChanged > 0 || isBestChanged || missing + withoutLaps + notWritten > 0
    }

    /// What was changed from a video, and what came of it.
    public var summary: String {
        [origin?.words, origin != nil && total == 0 ? nil : result].compactMap(\.self).joined(separator: " ")
    }

    /// "5 sessions timed again. The best lap changed in 2, and your personal best at Sonoma is now 1:58.40 (was
    /// 1:59.00)."
    public var result: String {
        func sessions(_ count: Int) -> String { "\(count) session\(count == 1 ? "" : "s")" }
        func kept(_ count: Int, _ one: String, _ more: String) -> String? {
            guard count > 0 else { return nil }
            let whose = count == 1 ? "its" : "their"
            let what =
                switch work {
                case .line: "\(whose) laps"
                case .sectors: "\(whose) sectors"
                case .both: "what \(count == 1 ? "it" : "they") had"
                }
            return "\(sessions(count)) kept \(what): \(count == 1 ? one : more)."
        }
        let timed = max(0, done - missing - withoutLaps - notWritten)
        let isDone =
            switch work {
            case .line: "timed"
            case .sectors: "split into the circuit's sectors"
            case .both: "timed or split"
            }
        var parts = ["\(sessions(timed)) \(isDone) again."]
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
                withoutLaps, work == .sectors ? "its file gives other laps now" : "the line gives it none",
                work == .sectors ? "their files give other laps now" : "the line gives them none"),
            kept(notWritten, "it could not be written", "they could not be written"),
        ].compactMap(\.self)
        return parts.joined(separator: " ")
    }
}
