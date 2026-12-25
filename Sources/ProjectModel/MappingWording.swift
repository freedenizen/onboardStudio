import Foundation
import TelemetryKit

/// What a video says about following the Logbook's attribute mapping (#933): in the status line, the inspector
/// and the question asked of a video that has a mapping of its own.
public enum MappingWording {
    /// The attributes by name, in the order the Attributes window lists them, the rest of a long list counted.
    static func names(_ roles: Set<String>) -> String {
        let order = ChannelRole.mappableAttributes.map(\.identifier)
        let sorted = roles.sorted {
            (order.firstIndex(of: $0) ?? order.count, $0) < (order.firstIndex(of: $1) ?? order.count, $1)
        }
        var names = sorted.map(ChannelRole.pickerTitle(forIdentifier:))
        if names.count > 5 { names = names.prefix(4) + ["\(names.count - 4) more"] }
        return names.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }

    /// The Logbook's mapping is not what the video had, and the video has taken it.
    public static func followed(_ roles: Set<String>) -> String {
        "This video followed the Logbook's attribute mapping, which has changed for \(names(roles))."
    }

    /// The driver had it follow.
    public static func follows(_ file: String, session: String) -> String {
        "“\(file)” follows the Logbook's attribute mapping of its session now: \(session)."
    }

    /// What relinking a file did to its mapping; `nil` when it did nothing.
    public static func relinked(_ file: String, _ outcome: RelinkedMapping) -> String? {
        switch outcome {
        case .unchanged: nil
        case .stopped:
            "“\(file)” is another file now and no longer follows the Logbook's mapping. It keeps the one it had, "
                + "which you change with Map Attributes… under the file's name."
        case .followsAgain: "“\(file)” is its session's file again and follows the Logbook's mapping."
        case .couldFollow:
            "“\(file)” is its session's file again, and keeps the mapping it has, which is not the Logbook's now. "
                + "To change that, choose Follow the Logbook's Mapping… in the inspector."
        }
    }

    /// Of a file that keeps its copy though its session is here: in the inspector, and in the window, where it
    /// is changed.
    public static let keepsCopy =
        "This file does not follow the Logbook's mapping since it was relinked. The video keeps a mapping for it alone."
    /// The same of one whose session is not in this Logbook.
    public static let keepsSessionsCopy =
        "This file’s session is not in this Logbook. The video keeps the mapping it had there."

    /// Files just added that are sessions of the Logbook and are not read as it reads them. `isUnreadable`: for
    /// want of the cars, and not because something is set in the video.
    public static func passesOver(_ files: [String], isUnreadable: Bool = false) -> String {
        let named = files.map { "“\($0)”" }.formatted(.list(type: .and).locale(Locale(identifier: "en")))
        let one = files.count == 1
        let why =
            isUnreadable
            ? "The Logbook's cars could not be read, so \(named) \(one ? "does" : "do") not follow its mapping."
            : "\(named) \(one ? "reads" : "read") the mapping set in this video, not the Logbook's for "
                + "\(one ? "its session" : "their sessions")."
        return why + " To change that, select the file and choose Follow the Logbook's Mapping… in the inspector."
    }

    /// Asked for while the video is read again: the answer hangs on what is in it.
    public static let askedSoon =
        "The video is being read. Following the Logbook's mapping is taken up as soon as that is done."

    /// The session took the video's mapping. The video's Undo does not take that back.
    public static func kept(_ question: MappingQuestion, file: String, session: String) -> String {
        "The session \(session) has this video's mapping of \(names(question.roles)) now, and “\(file)” follows it. "
            + "Undo in the video does not take it from the session: choose Session ▸ Map Attributes… in the "
            + "Logbook, and Undo there, before you quit."
    }

    /// An answer, or an offer taken up, that is not about the video and the Logbook as they are now.
    public static let askAgain =
        "The video or the Logbook has changed since you chose, so nothing was done. Choose Follow the Logbook's "
        + "Mapping… again if the file still offers it."

    /// The question's words. What the answers change is said before one is chosen. `laps` names the sessions of
    /// `question.laps`.
    public static func words(_ question: MappingQuestion, file: String, session: String, laps: [String] = []) -> String
    {
        var parts: [String] = []
        if question.roles.isEmpty {
            parts.append("“\(file)” is read and shown the same as the Logbook's session \(session).")
        } else {
            parts.append(
                "This video and the Logbook map \(names(question.roles)) differently for “\(file)”, which is the "
                    + "Logbook's session \(session).")
            parts.append(keeping(question))
            parts.append("Using the Logbook's changes how this video reads and shows the file.")
        }
        if !question.laps.isEmpty {
            let named = laps.sorted().formatted(.list(type: .and).locale(Locale(identifier: "en")))
            let which = named.isEmpty ? "another session" : named
            parts.append(
                (question.canKeep ? "Either way, the" : "The")
                    + " lap this video draws from \(which) is then read with "
                    + "the Logbook's mapping too, which can change its timer, its callouts and its coaching.")
        }
        return parts.joined(separator: " ")
    }

    private static func keeping(_ question: MappingQuestion) -> String {
        guard question.canKeep else {
            return "The session cannot take this video's mapping: its car, or the mapping for all sessions, sets "
                + "something there that this video leaves to the data."
        }
        let replaced =
            question.replaced.isEmpty
            ? "" : " It replaces what is set for the session itself for \(names(question.replaced))."
        return
            "Keeping this video's mapping sets it for the session in the Logbook.\(replaced) Coaching, the session's "
            + "figures and every other video that follows the session will be read with it."
    }
}
