import Foundation
import TelemetryKit

/// How the file of a session's other logger lies against the session's own (#936): the two clocks seldom agree, so
/// a time in the one is another time in the other. It is the session's fact, kept on the record of the logger's file
/// (`LogbookEntry.SourceFile.lineUp`). A file without one is not lined up.
public struct LoggerLineUp: Hashable, Sendable {
    /// How it was reached.
    public enum Origin: Hashable, Sendable {
        /// A channel both files recorded reads the same there: which one, by its `ChannelRole.identifier`, and how
        /// well (`DataAlignment.Result.score`).
        case match(role: String, score: Double)
        /// The driver set it.
        case byHand
    }

    /// Seconds to add to a time in the logger's file to reach the same moment in the session's own.
    public var offset: Double
    public var origin: Origin

    public init(offset: Double, origin: Origin) {
        self.offset = offset
        self.origin = origin
    }

    /// The match as a line-up to keep; `nil` for one that is not good enough to trust (#842).
    public init?(_ result: DataAlignment.Result) {
        guard result.isConfident, result.offset.isFinite else { return nil }
        self.init(offset: result.offset, origin: .match(role: result.role.identifier, score: result.score))
    }
}

extension LoggerLineUp: Codable {
    private enum CodingKeys: String, CodingKey { case offset, origin, role, score }
    private enum Kind: String, Codable { case match, byHand }

    /// Throws for one reached in a way this build does not know, which `SourceFile` then reads as none.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let origin: Origin =
            switch try c.decode(Kind.self, forKey: .origin) {
            case .match:
                .match(role: try c.decode(String.self, forKey: .role), score: try c.decode(Double.self, forKey: .score))
            case .byHand: .byHand
            }
        self.init(offset: try c.decode(Double.self, forKey: .offset), origin: origin)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(offset, forKey: .offset)
        switch origin {
        case .match(let role, let score):
            try c.encode(Kind.match, forKey: .origin)
            try c.encode(role, forKey: .role)
            try c.encode(score, forKey: .score)
        case .byHand: try c.encode(Kind.byHand, forKey: .origin)
        }
    }
}

// MARK: - On a session

extension LogbookEntry {
    /// Those of its other loggers that are lined up with its file, which are read with it. One that is not is
    /// read by nothing.
    public var linedUpFiles: [SourceFile] { furtherFiles.filter { $0.lineUp != nil } }

    /// Which of its other loggers' files are read with it, in a sentence; `nil` when it has none.
    public var otherLoggersRead: String? {
        guard !furtherFiles.isEmpty else { return nil }
        let one = furtherFiles.count == 1
        if linedUpFiles.count == furtherFiles.count {
            return one ? "Its other logger’s file is read with it." : "Its other loggers’ files are read with it."
        }
        guard linedUpFiles.isEmpty else {
            return "Of its other loggers, only the files that are lined up with it are read with it."
        }
        return one
            ? "Its other logger’s file is not lined up with it, so it is not read."
            : "Its other loggers’ files are not lined up with it, so they are not read."
    }

    /// The record of the other logger whose bytes hash to `contentHash`.
    public func furtherFile(contentHash: String) -> SourceFile? {
        furtherFiles.first { $0.contentHash == contentHash }
    }

    /// This entry as a window hands it back edited, with its other loggers lined up as they are on `latest`: the
    /// window may have held it since before one was. A line-up is changed by `Logbook.lineUpFurtherFile` alone.
    public func keepingLineUps(of latest: LogbookEntry) -> LogbookEntry {
        var entry = self
        for index in entry.furtherFiles.indices {
            guard let now = latest.furtherFile(contentHash: entry.furtherFiles[index].contentHash) else { continue }
            entry.furtherFiles[index].lineUp = now.lineUp
        }
        return entry
    }

    /// This entry as an edit that began from `before` left it, with the line-ups that edit did not make as they are
    /// `now`: one worked out, or set, since is not taken away by undoing something else. One the edit did make is
    /// written only where it still is what the edit found.
    func keepingLineUps(of now: LogbookEntry, madeSince before: LogbookEntry?) -> LogbookEntry {
        var entry = self
        for index in entry.furtherFiles.indices {
            let hash = entry.furtherFiles[index].contentHash
            guard let current = now.furtherFile(contentHash: hash) else { continue }
            let old = before?.furtherFile(contentHash: hash)?.lineUp
            if entry.furtherFiles[index].lineUp == old || current.lineUp != old {
                entry.furtherFiles[index].lineUp = current.lineUp
            }
        }
        return entry
    }
}

extension Logbook {
    /// Lines up the other logger whose bytes hash to `contentHash` with the session `entryID` it is kept on, or has it
    /// not lined up with `nil`. Returns whether that changed anything: not when the session or the file on it has
    /// gone, nor for an offset that is no number.
    @discardableResult
    public func lineUpFurtherFile(contentHash: String, of entryID: UUID, as lineUp: LoggerLineUp?) throws -> Bool {
        guard lineUp?.offset.isFinite ?? true, var entry = entry(id: entryID),
            let index = entry.furtherFiles.firstIndex(where: { $0.contentHash == contentHash }),
            entry.furtherFiles[index].lineUp != lineUp
        else { return false }
        entry.furtherFiles[index].lineUp = lineUp
        try save(entry)
        return true
    }
}

extension LogbookEditName {
    /// "Line Up ecu.csv": another logger lined up with its session, by a channel or by hand (#936).
    public static func liningUpFurtherFile(named name: String) -> String { "Line Up \(name)" }
}
