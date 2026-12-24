import Foundation

/// Why a chosen lap of a Logbook session has no picture in the lap analysis (#895). Comparing
/// with another day's lap showed that lap's video alone, and nothing said that this session's clip
/// was still being lined up, or could not be.
public enum MissingPicture: Sendable, Equatable, CaseIterable {
    /// Its clip is being lined up with it from its sound and movement.
    case liningUp
    /// Its clip could not be lined up from its sound and movement.
    case couldNotLineUp
    /// Its clip's file is not where it was.
    case notFound
    /// No clip was given to its session.
    case noVideo
    /// Its session has clips, and none of them covers the lap.
    case notCovered
    /// Its clip has a place, and neither the Logbook nor its file says how long it is (#929).
    case lengthUnknown

    /// How the session's clips stand with being lined up, as the app's line-up queue knows it.
    public enum LineUp: Sendable, Equatable {
        case working, noMatch, fileMissing
    }

    /// Why a lap with no picture has none: a line-up under way or failed first, then whether its
    /// session has any clip.
    public init(lineUp: LineUp?, sessionHasClips: Bool) {
        switch lineUp {
        case .working: self = .liningUp
        case .noMatch: self = .couldNotLineUp
        case .fileMissing: self = .notFound
        case nil: self = sessionHasClips ? .notCovered : .noVideo
        }
    }

    /// The line under the picture: "No picture of Lap 4: its session has no video."
    public func line(lap label: String) -> String {
        "No picture of \(label): \(reason)."
    }

    var reason: String {
        switch self {
        case .liningUp: "its clip is being lined up with it from its sound and movement"
        case .couldNotLineUp: "its clip could not be lined up with it from its sound and movement"
        case .notFound: "its clip could not be found where it was"
        case .lengthUnknown: "its clip's file does not say how long it is"
        case .noVideo: "its session has no clip"
        case .notCovered: "none of its session's clips covers it"
        }
    }
}
