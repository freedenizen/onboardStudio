import Foundation

/// Why a chosen lap of a Logbook session has no picture in the lap analysis (#895). Comparing
/// with another day's lap showed that lap's video alone, and nothing said that this session's clip
/// was still being lined up, or could not be.
public enum MissingPicture: Sendable, Hashable {
    /// Its clip is being lined up with it from its sound and movement.
    case liningUp
    /// Its clip could not be lined up from its sound and movement.
    case couldNotLineUp
    /// Its clip's file is not where it was.
    case notFound
    /// What is looked at is in later files of its clip's recording that are not where they were, by name (#1086).
    case filesNotFound([String])
    /// No clip was given to its session.
    case noVideo
    /// Its session has clips, and none of them covers the lap.
    case notCovered
    /// Its clip has a place, and neither the Logbook nor its file says how long it is (#929).
    case lengthUnknown
    /// Nothing puts its clip on its session's clock, and nothing is trying to (#934).
    case notLinedUp
    /// Its clip's file is there and has no picture that can be read (#934).
    case unreadable
    /// Its clip does not run at the moment looked at (#934).
    case notThen
    /// The car does not come to the line looked at (#934).
    case notCrossed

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

    /// "file GX020001.MP4 could not be found where it was".
    public static func couldNotBeFound(_ names: [String]) -> String {
        let files = MissingFiles.words(names)
        return names.count == 1
            ? "file \(files) could not be found where it was" : "files \(files) could not be found where they were"
    }

    var reason: String {
        switch self {
        case .liningUp: "its clip is being lined up with it from its sound and movement"
        case .couldNotLineUp: "its clip could not be lined up with it from its sound and movement"
        case .notFound: "its clip could not be found where it was"
        case .filesNotFound(let names): "its clip's \(Self.couldNotBeFound(names))"
        case .lengthUnknown: "its clip's file does not say how long it is"
        case .noVideo: "its session has no clip"
        case .notCovered: "none of its session's clips covers it"
        case .notLinedUp: "its clip is not lined up with it yet"
        case .unreadable: "its clip's picture cannot be read"
        case .notThen: "its clip does not show that place"
        case .notCrossed: "the car does not come to that line"
        }
    }

    /// Why **Start/Finish and Sectors…** has no picture of the place looked at, and what there is to do about it
    /// (#934). Line Up… is behind the sheet, which would lose what is placed in it if it opened that itself.
    public var wordsInSheet: String {
        switch self {
        case .liningUp: "The clip is being lined up with the session from its sound and movement."
        case .couldNotLineUp, .notLinedUp:
            "The clip is not lined up with the session yet. Choose Line Up… beside it under Clips, in the session's "
                + "detail."
        case .notFound:
            "The clip is not where the Logbook has it. Put it back or connect its disk, then open this sheet again."
        case .filesNotFound(let names):
            names.count == 1
                ? "The clip's file \(MissingFiles.words(names)) is not where the Logbook has it. Put it back or "
                    + "connect its disk, then open this sheet again."
                : "The clip's files \(MissingFiles.words(names)) are not where the Logbook has them. Put them back or "
                    + "connect their disk, then open this sheet again."
        case .lengthUnknown, .unreadable: "The clip's picture cannot be read."
        case .noVideo: "The session has no clip."
        case .notCovered: "The clip does not have the best lap."
        case .notThen: "The clip does not show this place."
        case .notCrossed: "The car does not come to this line."
        }
    }
}
