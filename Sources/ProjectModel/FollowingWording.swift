import Foundation
import TelemetryKit

/// What a video says about following the Logbook's line-up (#930): in the status line, the inspector and
/// the question asked of a video that has a line-up of its own.
public enum FollowingWording {
    /// A clip by its name in the video, and how far its line-up moved, or differs.
    public struct Move: Hashable, Sendable {
        public let clip: String
        /// Later on the session's clock when positive.
        public let seconds: Double

        public init(clip: String, seconds: Double) {
            self.clip = clip
            self.seconds = seconds
        }
    }

    /// "0.5 s", "1:12": an amount to read, never its sign. Under a hundredth it is only that.
    public static func amount(_ seconds: Double) -> String {
        let size = abs(seconds)
        if size < 0.005 { return "less than 0.01 s" }
        if size < 60 { return "\(size.formatted(.number.precision(.fractionLength(0...2)))) s" }
        return TimeParsing.lapTimeString(size, decimals: 0)
    }

    private static func way(_ seconds: Double) -> String { "\(amount(seconds)) \(seconds > 0 ? "later" : "earlier")" }

    /// What to say of `changes`: a clip that was split is one recording, so parts that moved alike are said
    /// once, and a part that moved by another amount is said too.
    public static func moves(_ changes: [LineUpChange], in project: Project) -> [Move] {
        var told: [UUID: [Double]] = [:]
        return changes.compactMap { change in
            guard let clip = project.input(change.input), let id = clip.logbookClip?.clipID else { return nil }
            guard !told[id, default: []].contains(where: { abs($0 - change.seconds) <= SyncSettings.seatTolerance })
            else { return nil }
            told[id, default: []].append(change.seconds)
            return Move(clip: clip.label, seconds: change.seconds)
        }
    }

    /// The Logbook's line-up is not what the video had, and the video has taken it.
    public static func moved(_ moves: [Move]) -> String {
        guard let first = moves.first else { return "" }
        if moves.count == 1 {
            return "This video followed the Logbook's line-up: “\(first.clip)” starts \(way(first.seconds)) in its "
                + "session than it did here."
        }
        let each = moves.map { "“\($0.clip)” \(way($0.seconds))" }.formatted(.list(type: .and))
        return "This video followed the Logbook's line-up. In their session, clips start: \(each) than they did here."
    }

    /// Clips just added, where the Logbook has them.
    public static func arrived(_ clips: [(name: String, placement: ClipRecord.Placement)]) -> String {
        let each = clips.map { "“\($0.name)” is \(standing($0.placement))" }.formatted(.list(type: .and))
        return "In step with the Logbook: \(each)."
    }

    private static func standing(_ placement: ClipRecord.Placement) -> String {
        placement == .ownSession ? "the recording the session's data came from" : placement.phrase
    }

    /// The Logbook is working out where in its session the clip is.
    public static func liningUp(_ clip: String) -> String {
        "The Logbook is lining “\(clip)” up with its session by its sound and movement; this video follows."
    }

    /// The Logbook has the clip with its session and does not know where in it.
    public static func notLinedUp(_ clip: String) -> String {
        "The Logbook has not lined “\(clip)” up with its session yet. Choose Line Up in Logbook… to place it, and "
            + "this video follows."
    }

    /// Why a clip that is in the Logbook with this video's session keeps a sync of its own.
    public static func keepsItsOwn(_ clip: String, besides holding: [String]) -> String {
        let names = holding.map { "“\($0)”" }.formatted(.list(type: .and))
        return "“\(clip)” is in the Logbook with this session, but keeps a line-up of its own: the data here may be "
            + "lined up with \(names), which \(holding.count == 1 ? "does" : "do") not follow the Logbook. Choose "
            + "Follow the Logbook's Line-Up… in the inspector to change that."
    }

    /// The driver lined the data up while the Logbook was still looking for the clip's place.
    public static func keepsYours(_ clip: String) -> String {
        "“\(clip)” is in the Logbook with this session now. This video keeps the line-up you gave it; choose Follow "
            + "the Logbook's Line-Up… in the inspector to change that."
    }

    // MARK: - The question

    /// What a video's own line-up and the Logbook's differ by, and what each answer changes. `isOwnRecording`:
    /// the session's data came from one of the clips themselves.
    public static func words(_ question: FollowQuestion, canKeep: Bool, isOwnRecording: Bool = false) -> String {
        var parts: [String] = []
        if !question.moves.isEmpty {
            let each = question.moves.map { "“\($0.clip)” starts \(way($0.seconds))" }.formatted(.list(type: .and))
            parts.append("In this video, \(each) in the session than in the Logbook.")
        } else if question.notLinedUp.isEmpty {
            parts.append("Following the Logbook's line-up moves this session's clips or data in this video.")
        }
        if !question.notLinedUp.isEmpty {
            parts.append("The Logbook has not lined \(names(question.notLinedUp)) up with the session yet.")
        }
        if canKeep {
            parts.append(
                "Keeping this video's line-up makes it the Logbook's: Coaching, the Analysis picture and every other "
                    + "video that follows this session will show it.")
        } else if isOwnRecording {
            parts.append("The session's data came from the clip itself, so its place in the Logbook cannot change.")
        } else {
            parts.append(
                "The Logbook has one line-up for a session and this video has more than one, so the Logbook cannot "
                    + "take this video's.")
        }
        if !question.moves.isEmpty || question.notLinedUp.isEmpty {
            parts.append("Using the Logbook's changes this video alone: its clips and data move to match.")
        }
        if !question.staying.isEmpty {
            parts.append(
                "\(names(question.staying)) \(question.staying.count == 1 ? "is" : "are") not in the Logbook with "
                    + "this session, and will not move with it.")
        }
        return parts.joined(separator: " ")
    }

    private static func names(_ clips: [String]) -> String {
        clips.map { "“\($0)”" }.formatted(.list(type: .and))
    }
}
