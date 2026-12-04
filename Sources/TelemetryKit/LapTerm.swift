import Foundation

/// The three laps a session is summed up by, and the one sentence that says what each is (#761).
/// The sentence is the help tag wherever the name is a label — a session's detail in the Logbook,
/// Trends' legend, Coaching's Compared With menu, the stat card's inspector — so the words are
/// written once and cannot drift apart. The user guide defines all three under one heading.
public enum LapTerm: CaseIterable, Sendable {
    /// The quickest complete lap.
    case best
    /// The best sector of each lap spliced into one (`CoachingReference.compositeOptimal`).
    case optimal
    /// The quickest lap-length stretch starting anywhere (`CoachingReference.fastestRolling`).
    case fastestRolling

    /// The anchor of the user guide's heading that defines the three, where they are first met:
    /// *Best lap, optimal lap and fastest rolling lap* in the chapter on the Logbook.
    public static let guideSection = "best-lap-optimal-lap-and-fastest-rolling-lap"

    /// What it is, in one sentence of a driver's words: a help tag. `noun` is "run" for a session
    /// on a point-to-point course (#552), which has a best and an optimal run and no rolling one.
    public func help(noun: String = "lap") -> String {
        switch self {
        case .best:
            noun == "lap"
                ? "The session's quickest complete lap, timed from the line to the line"
                : "The session's quickest \(noun) from the start to the finish"
        case .optimal:
            "The best sector of each \(noun) spliced together: a \(noun) you have already driven in pieces"
        case .fastestRolling:
            "The quickest lap-length stretch of the session starting anywhere, not only at the line: "
                + "often quicker than any timed lap"
        }
    }
}
