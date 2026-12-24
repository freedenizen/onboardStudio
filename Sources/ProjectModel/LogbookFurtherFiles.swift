import Foundation

/// A session's other loggers (#841). A car often carries two: the GPS logger that times the laps
/// and an ECU or CAN logger with the revs, the throttle and the pressures. The second file is the
/// same drive, not a session of its own, so it is kept on the session's entry (`furtherFiles`)
/// rather than entered beside it, where it counted the drive twice in the car's totals and grip.
extension LogbookEntry {
    /// The entry with `source` among its other loggers, once: a file it has already, as its own
    /// file or another logger's, leaves it as it is.
    public func adding(furtherFile source: SourceFile) -> LogbookEntry {
        guard source.contentHash != file.contentHash,
            !furtherFiles.contains(where: { $0.contentHash == source.contentHash })
        else { return self }
        var entry = self
        entry.furtherFiles.append(source)
        return entry
    }

    /// The other logger whose file is `url`: the one recorded at that path, else the one of that
    /// name (the folder moved), else `nil`. How a project's input finds its file again when the
    /// file has moved, as the session's own file is found.
    public func furtherFile(for url: URL) -> SourceFile? {
        let path = url.standardizedFileURL.path
        return furtherFiles.first { URL(fileURLWithPath: $0.path).standardizedFileURL.path == path }
            ?? furtherFiles.first { URL(fileURLWithPath: $0.path).lastPathComponent == url.lastPathComponent }
    }
}

extension Logbook {
    /// Keeps `source` on the session `entryID` as one of its other loggers, and returns the session
    /// as saved; `nil` when there is no such session.
    @discardableResult
    public func addFurtherFile(_ source: LogbookEntry.SourceFile, to entryID: UUID) throws -> LogbookEntry? {
        guard let entry = entry(id: entryID) else { return nil }
        let joined = entry.adding(furtherFile: source)
        if joined != entry { try save(joined) }
        return joined
    }

    /// Takes the logger whose bytes hash to `contentHash` off the session `entryID`. The file is
    /// not touched; it is only no longer the session's.
    public func removeFurtherFile(contentHash: String, from entryID: UUID) throws {
        guard var entry = entry(id: entryID), entry.furtherFiles.contains(where: { $0.contentHash == contentHash })
        else { return }
        entry.furtherFiles.removeAll { $0.contentHash == contentHash }
        try save(entry)
    }
}

/// Whose a data file is, when it is added to a project that has data already (#841): the app asks
/// rather than deciding, and proposes an answer from the clocks.
public enum WhoseFile: String, Hashable, Sendable, CaseIterable {
    /// Another logger of the drive already in the project.
    case thisSession
    /// A session of its own: another car, another circuit, another run.
    case newSession
    /// Another logger of a session the Logbook has already.
    case anotherSession
    /// Not added to the project at all.
    case dontAdd

    /// The answer proposed for a file whose clock runs over `file`, added to a project whose first
    /// data file ran over `first`: the same drive when the two overlap, a new session when they do
    /// not or either has no clock. Only proposed: a second logger's clock is often wrong.
    public static func proposal(file: ClosedRange<Double>?, first: ClosedRange<Double>?) -> WhoseFile {
        guard let file, let first else { return .newSession }
        return file.overlaps(first) ? .thisSession : .newSession
    }

    /// The sessions a file recorded at `date` may belong to, in the order to offer them: those of
    /// the same day first, nearest in time first, then every other, newest first.
    public static func sessions(near date: Date?, in entries: [LogbookEntry], calendar: Calendar = .current)
        -> (sameDay: [LogbookEntry], others: [LogbookEntry])
    {
        // The file's own time where it has one, to the minute; else the day it counts on.
        func time(_ entry: LogbookEntry) -> Date { entry.date ?? entry.when }
        guard let date else { return ([], entries.sorted { time($0) > time($1) }) }
        let sameDay =
            entries
            .filter { calendar.isDate(time($0), inSameDayAs: date) }
            .sorted { abs(time($0).timeIntervalSince(date)) < abs(time($1).timeIntervalSince(date)) }
        let ids = Set(sameDay.map(\.id))
        return (sameDay, entries.filter { !ids.contains($0.id) }.sorted { time($0) > time($1) })
    }
}

extension LogbookEditName {
    /// "Remove ecu.csv from Session": a logger taken off the session it was kept on (#841).
    public static func removingFurtherFile(named name: String) -> String { "Remove \(name) from Session" }
}

extension LogbookEntry.SourceFile {
    /// Where the file is now: the bookmark first, the path when the bookmark fails; `nil` when
    /// neither leads to a file. `mounting` as in `ClipRecord.resolveFile(mounting:)`.
    public func resolve(mounting: Bool = true) -> URL? {
        if let bookmark {
            var stale = false
            let options: URL.BookmarkResolutionOptions = mounting ? [] : [.withoutMounting, .withoutUI]
            if let url = try? URL(resolvingBookmarkData: bookmark, options: options, bookmarkDataIsStale: &stale),
                FileManager.default.fileExists(atPath: url.path)
            {
                return url
            }
        }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
