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

    /// The question's words. What the two answers change is said before either is chosen.
    public static func words(_ question: MappingQuestion, file: String, session: String) -> String {
        let keep =
            question.own != nil
            ? "Keeping this video's mapping sets it for the session in the Logbook: Coaching, the session's figures "
                + "and every other video that follows the session will be read with it."
            : "The session cannot take this video's mapping: its car, or the mapping for all sessions, sets something "
                + "there that this video leaves to the data."
        return "This video and the Logbook map \(names(question.roles)) differently for “\(file)”, which is the "
            + "Logbook's session \(session). \(keep) Using the Logbook's changes how this video reads and shows "
            + "the file."
    }
}
