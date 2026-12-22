import Foundation
import TelemetryKit

/// Why a logger's file could not be read. `description` is the reader's account, for the log and
/// the command line; `errorDescription` is the driver's (#757): what is wrong with the file and what
/// to do, with no type name and no number — the Logbook's report printed "The operation couldn't be
/// completed. (Importers.ImportError error 0.)". A new case gets both.
public enum ImportError: LocalizedError, Equatable, CustomStringConvertible {
    case unreadableText
    case unrecognisedFormat
    case missingHeader(String)
    case missingColumn(String)
    case noData
    case malformed(String)

    public var description: String {
        switch self {
        case .unreadableText: "The file is not readable as text."
        case .unrecognisedFormat: "The file format was not recognised."
        case .missingHeader(let what): "Missing header: \(what)."
        case .missingColumn(let name): "Required column not found: \(name)."
        case .noData: "The file contains no data rows."
        case .malformed(let detail): "Malformed file: \(detail)."
        }
    }

    public var errorDescription: String? {
        switch self {
        case .unreadableText: "It is not text this app can read, so it may be damaged; export it again from the logger."
        case .unrecognisedFormat: "It is not a data file this app reads. \(FormatDetector.formatsInFull)"
        case .missingHeader:
            "The start of the file, where the logger says what it recorded, is missing or damaged; export it "
                + "again from the logger."
        case .missingColumn(let name):
            "It has no \(name) column, which a file of its kind always has; export it again from the logger."
        case .noData: "Nothing was recorded in it. If the logger recorded that session, export it again."
        case .malformed: "It is damaged or cut short; export it again from the logger."
        }
    }
}

/// How sure an importer is that it can read a file.
public enum ImportConfidence: Int, Comparable, Sendable {
    case no = 0
    /// The extension matches but the content is not distinctive.
    case possible = 1
    /// The content matches a distinctive signature.
    case likely = 2
    /// The file explicitly declares this format.
    case certain = 3

    public static func < (lhs: ImportConfidence, rhs: ImportConfidence) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A cheap look at a file used for format detection without parsing everything.
public struct FileSniff: Sendable {
    public let url: URL
    public let fileExtension: String
    /// Up to the first 8 KB of the file decoded as text (empty if not decodable).
    public let head: String

    public init(url: URL, head: String) {
        self.url = url
        self.fileExtension = url.pathExtension.lowercased()
        self.head = head
    }

    public static func sniff(_ url: URL) throws -> FileSniff {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 8192) ?? Data()
        // Lossy decoding is deliberate: the 8 KB cut can split a multi-byte sequence.
        // swiftlint:disable:next optional_data_string_conversion
        var head = String(decoding: data, as: UTF8.self)
        if head.hasPrefix("\u{FEFF}") { head.removeFirst() }
        return FileSniff(url: url, head: head)
    }

    public var firstLine: Substring {
        head.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).first ?? ""
    }
}

/// A reader for one telemetry file format.
public protocol TelemetryImporter: Sendable {
    /// Stable identifier such as `racerender-csv`.
    static var id: String { get }
    static var displayName: String { get }
    /// What the format is called where the app says which files it reads (#820); its
    /// `displayName` unless that is not what a driver would call it.
    static var formatName: String { get }
    static var fileExtensions: [String] { get }
    static func confidence(for sniff: FileSniff) -> ImportConfidence
    /// Parses the file into a raw table. Column roles are suggested, not final.
    func importFile(at url: URL) throws -> RawTable
    /// The table as a session built with `options` is to read it, for an importer that has learned
    /// more about its files since a project was saved (#921). Applied to the parsed table, which
    /// every reader of the file shares (`ParsedFileCache`), and never kept.
    func table(_ table: RawTable, readWith options: SessionBuilder.Options) -> RawTable
}

extension TelemetryImporter {
    public static var formatName: String { displayName }

    public func table(_ table: RawTable, readWith options: SessionBuilder.Options) -> RawTable { table }

    /// Convenience: import and build a session in one step. The file is read from disk only when
    /// it has not been read lately or has changed since (#482); the session is built afresh with
    /// `options` every time, so two readers with different settings share the reading and
    /// nothing else.
    public func importSession(at url: URL, options: SessionBuilder.Options = .init()) throws -> TelemetrySession {
        SessionBuilder.build(table(try parsedFile(at: url), readWith: options), options: options)
    }

    /// The file as this importer parses it, from the cache (`ParsedFileCache.current`, the shared
    /// one unless the task has its own) when the file is as it was when it was last read.
    public func parsedFile(at url: URL) throws -> RawTable {
        try ParsedFileCache.current.table(at: url, importerID: Self.id) { try importFile(at: url) }
    }
}
