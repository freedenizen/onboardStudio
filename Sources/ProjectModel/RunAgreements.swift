import Foundation

/// The start and the finish of a course in a video and in the Logbook (#934). They are set in the video and kept on
/// the session, so both can have changed: a window remembers what the two last agreed on, and only what was changed
/// in the video since goes to the Logbook.
public struct RunAgreements: Equatable, Sendable {
    /// `nil` is an agreement too: that the file is timed in laps.
    private var agreed: [InputID: RunLines?] = [:]

    public enum Step: Sendable, Equatable {
        case none
        /// The video's go to the Logbook: they were changed here.
        case write
        /// The Logbook's come to the video: a session placed in runs elsewhere, or a video just opened.
        case take
    }

    public init() {}

    public func step(of input: InputID, video: RunLines?, logbook: RunLines?) -> Step {
        if video == logbook { return .none }
        guard let last = agreed[input] else { return .take }
        return video == last ? .take : .write
    }

    /// The two have the same lines now.
    public mutating func agree(on lines: RunLines?, of input: InputID) { agreed[input] = .some(lines) }

    /// Another file stands there: what was agreed on was about the one before.
    public mutating func forget(_ input: InputID) { agreed[input] = nil }
}
