import Foundation

extension LogbookEntry {
    /// The data file: its path when it was added, a bookmark that follows a move, and a hash of
    /// its bytes so the same file is never entered twice.
    public struct SourceFile: Hashable, Codable, Sendable {
        public var path: String
        public var bookmark: Data?
        /// SHA-256 of the file's bytes, hex.
        public var contentHash: String
        public var byteCount: Int
        public var importerID: String
        /// For one of the session's other loggers (`furtherFiles`), how it lies against the session's own file
        /// (#936); `nil` while it is not lined up, as every one kept before #936 is. Never set on the own file.
        public var lineUp: LoggerLineUp?

        public init(
            path: String, bookmark: Data? = nil, contentHash: String, byteCount: Int, importerID: String,
            lineUp: LoggerLineUp? = nil
        ) {
            self.path = path
            self.bookmark = bookmark
            self.contentHash = contentHash
            self.byteCount = byteCount
            self.importerID = importerID
            self.lineUp = lineUp
        }
    }
}

extension LogbookEntry.SourceFile {
    private enum CodingKeys: String, CodingKey {
        case path, bookmark, contentHash, byteCount, importerID, lineUp
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            path: try c.decode(String.self, forKey: .path),
            bookmark: try c.decodeIfPresent(Data.self, forKey: .bookmark),
            contentHash: try c.decode(String.self, forKey: .contentHash),
            byteCount: try c.decode(Int.self, forKey: .byteCount),
            importerID: try c.decode(String.self, forKey: .importerID),
            // One this build cannot read says no more than one that is absent: the session is still read.
            lineUp: try? c.decodeIfPresent(LoggerLineUp.self, forKey: .lineUp))
    }
}
