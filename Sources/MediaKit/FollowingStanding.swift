import ProjectModel

/// What the inspector says of a clip that follows the Logbook (#930).
public enum FollowingStanding {
    /// `nil` while the Logbook has not been asked, or its session's file cannot be read.
    public static func words(_ standing: LogbookFollowing.Standing?, clip: String) -> String {
        switch standing {
        case .linedUp(_, .ownSession)?: "“\(clip)”: \(ClipRecord.Placement.ownSession.phrase)."
        case .linedUp(_, let how)?: "“\(clip)” follows the Logbook: \(how.phrase)."
        case .notLinedUp?: "“\(clip)” follows the Logbook, which has not lined it up with its session yet."
        case .withAnotherSession?:
            "“\(clip)” is with another session in the Logbook now. This video keeps the line-up it had."
        case .notInLogbook?:
            "“\(clip)” is not in this Mac's Logbook. This video keeps the line-up it was saved with."
        case .countsOtherSeconds?:
            "The Logbook has the session of “\(clip)” from another file, whose seconds cannot be matched to this "
                + "one's. This video keeps the line-up it had."
        case nil:
            "“\(clip)” follows the Logbook. The session's file has not been read, so this is the line-up the video "
                + "was saved with."
        }
    }
}
