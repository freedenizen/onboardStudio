import ProjectModel

/// What is said of a video that does not follow its session's traffic marks (#937).
enum TrafficWording {
    static let undoFollow = "Use the Session’s Marks"
    static let undoSave = "Save Traffic Marks"
    static let undoSaveInVideo = "Save Traffic Marks to the Session"

    static func title(_ question: TrafficQuestion) -> String {
        question.differs
            ? "This video’s traffic marks are not its session’s"
            : "Laps left out in this video count in its session"
    }

    /// What each has marked, and what each answer does. `file` names the data file in a video with others.
    static func words(_ question: TrafficQuestion, file: String?) -> String {
        var words = ["The video has \(here(question))\(file.map { " in “\($0)”" } ?? "")."]
        if question.differs {
            words.append(
                "The session in the Logbook has \(question.sessions.isEmpty ? "none" : "\(question.sessions.count)").")
            if !question.sessions.isEmpty {
                words.append(
                    "Use the Session’s, and the video leaves those out and follows what is marked in Coaching.")
            }
            if question.canSave { words.append(saving(question)) }
        } else {
            words.append(
                "Save to the Session, and the session leaves \(question.ownLaps.count == 1 ? "it" : "them") out as "
                    + "well, and the video follows what is marked in Coaching.")
        }
        words.append("Close this to keep the video as it is.")
        return words.joined(separator: " ")
    }

    private static func here(_ question: TrafficQuestion) -> String {
        guard question.differs else { return laps(question) }
        let left = question.canSave && !question.ownLaps.isEmpty ? ", and \(laps(question))" : ""
        return corners(question.own.count) + left
    }

    /// The marks are the session's from then on: what takes them from it takes them from the video too.
    private static func saving(_ question: TrafficQuestion) -> String {
        "Save to the Session, and the session has the video’s"
            + (question.sessions.isEmpty ? "" : " in place of its own")
            + ". Every video that follows the session, this one too, leaves those out"
            + (question.inputs.count > 1 ? ", in each part of a split file," : "")
            + " until they are changed there, or taken back with the Logbook’s Undo."
    }

    private static func laps(_ question: TrafficQuestion) -> String {
        question.ownLaps.count == 1 ? "1 lap left out" : "\(question.ownLaps.count) laps left out"
    }

    private static func corners(_ count: Int) -> String {
        switch count {
        case 0: "no corner marked as traffic or a flag"
        case 1: "1 corner marked as traffic or a flag"
        default: "\(count) corners marked as traffic or a flag"
        }
    }

    /// Beside the comparison in the video.
    static func inVideo(_ question: TrafficQuestion) -> String {
        question.own.isEmpty
            ? "This video does not follow its session’s traffic marks, and has none of its own."
            : "This video does not follow its session’s traffic marks. It has its own: "
                + "\(corners(question.own.count))."
    }

    /// Beside the mark in Coaching.
    static let inCoaching =
        "The open video does not follow this session’s traffic marks. A mark here does not change it."

    static func saved(_ question: TrafficQuestion, session: String) -> String {
        let what = question.differs ? "traffic marks" : "laps left out"
        return "Saved the \(what) to \(session). The video follows what is marked there."
    }

    static let usesSessions =
        "The video leaves out the corners marked on its session, and follows what is marked there."
    static let keepsOwn = "The video stays as it is, and you are not asked again."
    static let notSaved = "The session could not be saved. The video stays as it is."
    static let changedMeanwhile = "The marks changed while the session was read, so nothing was saved. Try again."

    static func lapsNotSaved(_ why: LapsUnavailable) -> String {
        "The laps left out could not be saved to the session, so the video stays as it is. \(why.words)"
    }

    static let useHelp = "Leave out the corners marked on the session, now and as they are marked in Coaching"
    static let saveHelp = "Give the session what is marked in this video, and have the video follow the session"
    static let keep = "Keep the Video as It Is"
    static let keepHelp = "Leave the video and the session as they are, and do not ask again"
}
