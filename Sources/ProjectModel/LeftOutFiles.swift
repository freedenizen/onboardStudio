import Foundation

/// The files of a Logbook recording that a new video of its session is made without (#1089), and what the video says of
/// them.
public struct LeftOutFiles: Hashable, Sendable {
    /// Those that are not where the Logbook has them, by name.
    public let missing: [String]
    /// Those that are there, and that nothing gives a place in the recording without the missing ones.
    public let unplaced: [String]
    /// The recording goes on after them, at its own moment: the video is black in between.
    public let isFollowed: Bool

    public init(missing: [String], unplaced: [String] = [], isFollowed: Bool) {
        (self.missing, self.unplaced, self.isFollowed) = (missing, unplaced, isFollowed)
    }

    /// "Left out GX020001.MP4, which is not where the Logbook has it: the video is black there."
    public var words: String {
        let isOne = missing.count == 1
        var said =
            "Left out \(MissingFiles.words(missing)), which \(isOne ? "is" : "are") not where the Logbook has "
            + (isOne ? "it" : "them")
        if !unplaced.isEmpty {
            said +=
                ", and \(MissingFiles.words(unplaced)), whose place in the recording is not known without "
                + (isOne ? "it" : "them")
        }
        return said + (isFollowed ? ": the video is black there." : ".")
    }

    /// Of a recording whose first file is missing, so that none of it is in the video.
    public static func wholeRecording(_ first: String, files: Int) -> String {
        files > 1
            ? "Left out the recording that begins with \(first), which is not where the Logbook has it."
            : "Left out \(first), which is not where the Logbook has it."
    }
}
