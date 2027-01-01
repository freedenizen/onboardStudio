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

    /// What a file chosen in place of a data file's own is.
    public enum Match: Hashable, Sendable {
        /// The one the Logbook has the session from.
        case session
        /// The one it was, wherever that is now; it need not be the session's.
        case asBefore
        case other
    }

    /// What the file at `new` is, by its bytes. With no session here and the file it was gone, its name has to
    /// do. Reads files whole, so not on the main thread, and only those whose length leaves a doubt.
    public static func match(
        _ new: URL, session: LogbookEntry.SourceFile?, old: URL,
        hash: (URL) throws -> String = { try LogbookEntry.hash(of: $0).hex }
    ) -> Match {
        guard let size = Stamp(of: new)?.byteCount else { return .other }
        var known: String?
        func isNew(_ other: String?) -> Bool {
            guard let other else { return false }
            if known == nil { known = try? hash(new) }
            return known == other
        }
        if let session, session.byteCount == size, isNew(session.contentHash) { return .session }
        if let was = Stamp(of: old) {
            return was.byteCount == size && isNew(try? hash(old)) ? .asBefore : .other
        }
        return session == nil && new.lastPathComponent == old.lastPathComponent ? .asBefore : .other
    }
}

extension LogbookEntry.SourceFile {
    /// Whether the file at `url` is the one on record, by its bytes. One of another length is not read.
    public func isFile(at url: URL) -> Bool {
        FileContents.Stamp(of: url)?.byteCount == byteCount && (try? LogbookEntry.hash(of: url).hex) == contentHash
    }
}
