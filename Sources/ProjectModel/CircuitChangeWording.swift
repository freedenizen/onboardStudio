import Foundation

/// What a video says of a change to its circuit (#934).
public enum CircuitChangeWording {
    /// After how many sessions a change from a video times or splits again.
    public static let videosFollow = "Videos that follow them change too."
    public static let undoIsThere = "Open the Logbook to undo this."
    /// The same where the video took it as well, each with a step of its own.
    public static let undoIsInBoth = "Edit ▸ Undo takes it out of this video, and the Logbook's Undo off the circuit."
    public static let askAgain =
        "The video, or what the Logbook keeps for this circuit, was changed meanwhile, so nothing was done. Choose it "
        + "again."

    public static func looking(at title: String) -> String { "Looking at the sessions at \(title)…" }

    /// A definition that is there and cannot be read is not written over.
    public static func unreadable(_ title: String) -> String {
        "The settings kept for \(title) cannot be read, so nothing was changed."
    }
}
