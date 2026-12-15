import Foundation

/// A sentence the status line says about a step the app took for the user — a file lined up, a gap
/// left between recordings, a video cropped to fill the frame — kept with the project as that step
/// left it (#894).
///
/// The review undid both steps of adding a data file and the line still said the file was lined up.
/// Clearing the line on every Undo would lose what it says about something else: a file refused,
/// the doubt about whose data a file is, which the driver still needs after taking back a nudge of a
/// gauge. So the sentence goes only when an Undo leaves the project other than the step left it,
/// and comes back with the Redo that puts it back. Anything else the line says stays.
///
/// The project is compared whole, so a step the app folds into the one that added the file
/// (`FileAddition`) goes with that step's Undo: there is no step of its own to register a note with.
public struct StatusNote: Equatable, Sendable {
    /// What the status line says.
    public let words: String
    /// The project as the step left it.
    public let project: Project

    public init(_ words: String, after project: Project) {
        self.words = words
        self.project = project
    }

    /// What the status line says once an Undo or a Redo has made `project` the document's project,
    /// while it was saying `current`.
    public func status(afterUndo isUndo: Bool, of project: Project, showing current: String?) -> String? {
        if isUndo {
            return current == words && project != self.project ? nil : current
        }
        return current == nil && project == self.project ? words : current
    }
}
