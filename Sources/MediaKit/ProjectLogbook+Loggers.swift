import Foundation
import Importers
import ProjectModel
import TelemetryKit

/// Whose a data file is (#841). Every data file added to a project used to be entered in the
/// Logbook as a session, so an ECU's log added beside the GPS logger's counted the drive twice — in
/// the car's totals, its laps and its grip. A file added to a project that has data already, and
/// that the Logbook does not know, is now asked about: another logger of this session, a new
/// session, or another logger of a session the Logbook has. What decides whether to ask, what to
/// propose and how a file joins a session is here, where it is tested; the sheet is the app's.
extension ProjectLogbook {
    /// A data file about to be added to a project, read once so the question can be asked.
    public struct Reading: Sendable {
        public let url: URL
        public let contentHash: String
        public let byteCount: Int
        public let importerID: String
        /// The file read with default settings; `nil` when it cannot be read (the project then
        /// says why, as it does for any file it cannot read).
        public let session: TelemetrySession?
        /// The session the Logbook already has for the file: the same bytes, kept as a session's
        /// file or as another logger of one, or the same drive read from another file (#465).
        public let known: LogbookEntry?

        public init(
            url: URL, contentHash: String, byteCount: Int, importerID: String, session: TelemetrySession?,
            known: LogbookEntry?
        ) {
            self.url = url
            self.contentHash = contentHash
            self.byteCount = byteCount
            self.importerID = importerID
            self.session = session
            self.known = known
        }

        /// When the file ran, by its own clock, in seconds since 1970.
        public var clock: ClosedRange<Double>? { session.flatMap(ProjectLogbook.clock(of:)) }

        /// The day the file says it was recorded.
        public var date: Date? { clock.map { Date(timeIntervalSince1970: $0.lowerBound) } ?? session?.info.createdAt }
    }

    /// Reads `url` for the question: hashes it, looks for it in `logbook`, and reads its samples
    /// only when the Logbook does not know the bytes.
    public static func read(_ url: URL, logbook: Logbook) throws -> Reading {
        let (hash, bytes) = try LogbookEntry.hash(of: url)
        let importer = (try? FormatDetector.detect(url))?.id ?? "unknown"
        if let known = logbook.entry(forContentHash: hash) {
            return Reading(
                url: url, contentHash: hash, byteCount: bytes, importerID: importer, session: nil, known: known)
        }
        // Whose session it is, and so whose car, is what is being asked: only the mapping for all
        // sessions can be in force for it yet (#931).
        let settings = DataInputSettings(attributeMappings: .inSettings())
        let session = try? ProjectCompiler.importData(at: url, settings: settings)
        let twin = session.flatMap { session in
            (try? LogbookEntry.make(
                session: session, file: url, importerID: importer, circuitID: nil, hashed: (hash, bytes)))
                .flatMap { logbook.entry(sameSessionAs: $0) }
        }
        return Reading(
            url: url, contentHash: hash, byteCount: bytes, importerID: importer, session: session, known: twin)
    }

    /// Whether to ask whose the file is: only for a file added to a project that has data already
    /// (or after the first of several added at once), which the Logbook does not know and which
    /// can be read. The first data file of a project is entered as it always was, and a file the
    /// Logbook knows is found, with no question.
    public static func asks(about reading: Reading, projectHasData: Bool) -> Bool {
        projectHasData && reading.known == nil && reading.session != nil
    }

    /// When `session` ran by its own clock, in seconds since 1970: its first sample to its last,
    /// else its recorded start and its length; `nil` for a file with no clock.
    public static func clock(of session: TelemetrySession) -> ClosedRange<Double>? {
        if let range = session.timeRange, let start = session.epoch(forSessionTime: range.lowerBound),
            let end = session.epoch(forSessionTime: range.upperBound), end >= start
        {
            return start...end
        }
        guard let start = session.info.createdAt?.timeIntervalSince1970 else { return nil }
        return start...(start + max(session.duration, 0))
    }

    /// The file at `url` as one of a session's other loggers: its path, a bookmark that follows a
    /// move, and its bytes' hash, as a session's own file is kept.
    public static func furtherFile(at url: URL, importerID: String?, hashed: (hex: String, byteCount: Int)? = nil)
        throws -> LogbookEntry.SourceFile
    {
        let (hash, bytes) = try hashed ?? LogbookEntry.hash(of: url)
        let bookmark =
            (try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        let importer = importerID ?? (try? FormatDetector.detect(url))?.id ?? "unknown"
        return LogbookEntry.SourceFile(
            path: url.path, bookmark: bookmark, contentHash: hash, byteCount: bytes, importerID: importer)
    }

    /// Keeps the file at `url` on the session `entryID` as another of its loggers: the session's
    /// laps, figures, grip and counts are its own file's and stay as they were. Returns the
    /// session as saved; `nil` when the Logbook has no such session.
    @discardableResult
    public static func join(_ url: URL, importerID: String?, to entryID: UUID, logbook: Logbook) throws
        -> LogbookEntry?
    {
        try logbook.addFurtherFile(furtherFile(at: url, importerID: importerID), to: entryID)
    }

    /// Where another logger of the session `entryID` is now, when the project's path for it at
    /// `url` no longer resolves; `nil` when the Logbook has lost it too.
    public static func relinkedFurtherURL(for entryID: UUID, at url: URL, logbook: Logbook) -> URL? {
        logbook.entry(id: entryID)?.furtherFile(for: url)?.resolve()
    }

    /// The other way round: the project still has the logger's file at `url` and the session's
    /// record of it no longer leads anywhere; the record learns the new place. Returns whether
    /// anything was written.
    @discardableResult
    public static func relinkFurtherFile(of entryID: UUID, to url: URL, logbook: Logbook) -> Bool {
        guard var entry = logbook.entry(id: entryID), FileManager.default.fileExists(atPath: url.path) else {
            return false
        }
        let lost = entry.furtherFiles.indices.filter { entry.furtherFiles[$0].resolve() == nil }
        guard !lost.isEmpty else { return false }
        // The record of that name, else whichever lost record has the file's bytes.
        var index = lost.first {
            URL(fileURLWithPath: entry.furtherFiles[$0].path).lastPathComponent == url.lastPathComponent
        }
        if index == nil, let hash = try? LogbookEntry.hash(of: url).hex {
            index = lost.first { entry.furtherFiles[$0].contentHash == hash }
        }
        guard let index else { return false }
        entry.furtherFiles[index].path = url.path
        entry.furtherFiles[index].bookmark =
            (try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        try? logbook.save(entry)
        return true
    }

    /// Whose the user said a file is, in the question (#841).
    public enum Owner: Hashable, Sendable {
        /// Another logger of the drive already in the project: kept on the session of the
        /// project's first data file.
        case thisSession
        /// A session of its own, filed under `car` as the question showed it ("" for none).
        case newSession(car: String)
        /// Another logger of the Logbook's session `id`.
        case session(UUID)
    }

    /// What became of a data file in the Logbook.
    public enum Filing: Sendable {
        /// Entered as a session, or found as the one the Logbook has.
        case entered(Enrolment)
        /// Kept on a session as another of its loggers; `isNew` when it was not kept there before.
        case joined(LogbookEntry, isNew: Bool)
    }

    public enum FilingError: Error, LocalizedError {
        /// The session the file was to join is not in the Logbook (removed meanwhile, or the
        /// project's first data file was never entered).
        case noSession

        public var errorDescription: String? {
            "the session it belongs to is not in the logbook any more"
        }
    }

    /// Files the request's file as the user answered: no answer, or a new session, enters it as
    /// a session (`enter`) — under the car the question showed, for a new session; this session or
    /// another keeps it on that session (`join`). `thisSession` is the entry of the project's first
    /// data file. A file the Logbook knows by its bytes is found as it always is, whatever the
    /// answer, and as what it is there: a session's own file is that session, and a file kept with
    /// a session as another logger is that again, never the session's laps file.
    public static func file(
        _ request: Request, as owner: Owner?, thisSession: UUID?, into logbook: Logbook
    ) throws -> Filing {
        let hashed = try LogbookEntry.hash(of: request.url)
        if let known = logbook.entry(forContentHash: hashed.hex) {
            return known.file.contentHash == hashed.hex
                ? .entered(Enrolment(entry: known, isNew: false)) : .joined(known, isNew: false)
        }
        var request = request
        switch owner {
        case nil:
            return .entered(try enter(request, into: logbook))
        case .newSession(let car):
            request.car = car
            request.carIsChosen = true
            return .entered(try enter(request, into: logbook))
        case .thisSession, .session:
            let target: UUID? = if case .session(let id) = owner { id } else { thisSession }
            guard let target,
                let joined = try logbook.addFurtherFile(
                    furtherFile(at: request.url, importerID: request.importerID, hashed: hashed), to: target)
            else { throw FilingError.noSession }
            return .joined(joined, isNew: true)
        }
    }

    /// Which session *This Session* is: the session of the project's first data file, as the
    /// Logbook has it now — the entry the input remembers (`entryID`) while the Logbook still has
    /// it, else the session it was kept with as another logger (`joinedTo`), else the one its bytes
    /// are in. `nil` when the Logbook has none of them: there is no session to join. The question
    /// and the filing both ask this, so the sheet never offers a session the filing cannot find.
    public static func sessionOfFirstFile(entryID: UUID?, joinedTo: UUID?, at url: URL?, logbook: Logbook)
        -> LogbookEntry?
    {
        if let entryID, let entry = logbook.entry(id: entryID) { return entry }
        if let joinedTo, let entry = logbook.entry(id: joinedTo) { return entry }
        guard let url, let hash = try? LogbookEntry.hash(of: url).hex else { return nil }
        return logbook.entry(forContentHash: hash)
    }

    /// Whether a file about to be added will be a session the files after it can join: one the
    /// Logbook knows already, or one that can be read, and so will be entered once it has loaded.
    public static func willBeASession(_ reading: Reading?) -> Bool {
        guard let reading else { return false }
        return reading.known != nil || reading.session != nil
    }
}

extension ProjectLogbook.Filing {
    /// What the status line says of the filing of `fileName`; `nil` when there is nothing to tell.
    /// `title` names a session as the question whose a file is names it.
    ///
    /// *Already in the logbook* is news only of a file the user added by hand (#869). A file that
    /// came from the Logbook — a project made from a session, a session added to the project — was
    /// the Logbook's to begin with, and saying so reads as a mistake: nothing is said of it. A
    /// file the Logbook did not have is still news, wherever it came from.
    public func statusLine(of fileName: String, fromLogbook: Bool, title: (LogbookEntry) -> String) -> String? {
        switch self {
        case .entered(let enrolment):
            if enrolment.isNew { return "Entered \(enrolment.entry.title) in the logbook." }
            return fromLogbook ? nil : "\(fileName) is already in the logbook: \(title(enrolment.entry))."
        case .joined(let session, let isNew):
            if isNew {
                return "Kept \(fileName) with \(session.title) in the logbook, as another logger of that session: it "
                    + "is not a session of its own."
            }
            return fromLogbook ? nil : "\(fileName) is already in the logbook, as another logger of \(title(session))."
        }
    }
}
