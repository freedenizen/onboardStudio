import Foundation
import ProjectModel
import TelemetryKit

/// **Add Logger File…** on a session of the Logbook (#936): another logger's file of the same drive, kept with it and
/// lined up with its own when the match leaves no doubt.
extension ProjectLogbook {
    /// A file read and ready to be kept, lined up or not, with what came of lining it up.
    public struct LoggerToAdd: Sendable {
        public var file: LogbookEntry.SourceFile
        public var outcome: LoggerMatching.Outcome
    }

    /// Why a file is not kept with the session it was chosen for.
    public enum LoggerRefusal: Error, Hashable, Sendable {
        /// It is the session's own file.
        case isTheSessions
        /// It is one of its other loggers already.
        case isKeptAlready
        /// The Logbook has it as a session of its own.
        case isASession(LogbookEntry)
        /// It is kept with another session.
        case isKeptWith(LogbookEntry)
        /// No importer reads it.
        case notRead
    }

    /// Reads the file at `url` to be kept with `entry`, whose own file is `session` as `reading` has it; `nil` when that
    /// could not be read, and the file is then not lined up. Slow for a long log: call it off the main thread.
    public static func loggerToAdd(
        at url: URL, to entry: LogbookEntry, session: TelemetrySession?, as reading: SessionReading, logbook: Logbook
    ) throws -> LoggerToAdd {
        let hashed: (hex: String, byteCount: Int)
        do { hashed = try LogbookEntry.hash(of: url) } catch { throw LoggerRefusal.notRead }
        // On this session first: another may have the same bytes.
        if entry.file.contentHash == hashed.hex { throw LoggerRefusal.isTheSessions }
        if entry.furtherFile(contentHash: hashed.hex) != nil { throw LoggerRefusal.isKeptAlready }
        if let known = logbook.entry(forContentHash: hashed.hex) {
            throw known.file.contentHash == hashed.hex
                ? LoggerRefusal.isASession(known) : LoggerRefusal.isKeptWith(known)
        }
        var file = try furtherFile(at: url, importerID: nil, hashed: hashed)
        guard case .read(let logger) = LogbookReferences.logger(file, as: reading) else { throw LoggerRefusal.notRead }
        let outcome = session.map { LoggerMatching(session: $0, logger: logger).unasked() } ?? .sessionNotRead
        file.lineUp = outcome.lineUp
        return LoggerToAdd(file: file, outcome: outcome)
    }
}

extension LogbookEditName {
    /// "Add ecu.csv to Session": another logger's file kept with a session (#841, #936).
    public static func addingFurtherFile(named name: String) -> String { "Add \(name) to Session" }
}
