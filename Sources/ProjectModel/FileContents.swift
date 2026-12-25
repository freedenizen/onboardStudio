import Foundation

/// Whether a file elsewhere is the very one the Logbook has a session from (#933), by its bytes. Reading a long
/// log whole takes a while, so each file is hashed once, off the main thread, for as long as it stays as it is.
public struct FileContents: Sendable {
    /// A file as it is now: written again, it is another.
    public struct Stamp: Hashable, Sendable {
        let path: String
        let byteCount: Int
        let modified: Date?

        public init?(of url: URL) {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                let size = values.fileSize
            else { return nil }
            (path, byteCount, modified) = (url.standardizedFileURL.path, size, values.contentModificationDate)
        }
    }

    public enum Answer: Hashable, Sendable {
        case same, other
        /// Its hash is to be made first. Said once: until it is noted, the answer is `reading`.
        case unread
        case reading
    }

    private var hashes: [Stamp: String?] = [:]

    public init() {}

    /// Whether the file is `known`. One of another length is not, and need not be read to say so.
    public mutating func compare(_ stamp: Stamp, with known: LogbookEntry.SourceFile) -> Answer {
        guard stamp.byteCount == known.byteCount else { return .other }
        guard let hash = hashes[stamp] else {
            hashes[stamp] = .some(nil)
            return .unread
        }
        return hash.map { $0 == known.contentHash ? .same : .other } ?? .reading
    }

    /// `hash` is empty for a file that could not be read, which is no session's.
    public mutating func note(_ hash: String, of stamp: Stamp) { hashes[stamp] = hash }

    /// Whether the file at `new`, chosen for a data file that follows a session, is the session's: by its hash
    /// there, or without the session by the file it was; with neither at hand, by its name.
    ///
    /// Reads them whole, so not on the main thread.
    public static func isSame(_ new: URL, session: LogbookEntry.SourceFile?, old: URL) -> Bool {
        if let session, let stamp = Stamp(of: new), stamp.byteCount != session.byteCount { return false }
        guard let known = session?.contentHash ?? (try? LogbookEntry.hash(of: old).hex) else {
            return new.lastPathComponent == old.lastPathComponent
        }
        return (try? LogbookEntry.hash(of: new).hex) == known
    }
}
