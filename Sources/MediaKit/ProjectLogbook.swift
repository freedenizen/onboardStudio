import Foundation
import Importers
import ProjectModel
import TelemetryKit

/// Projects and the logbook knowing each other (#349): a data file added to a project becomes an
/// entry (or finds the one it already has, by its bytes); the entry lists the projects and the
/// exports made from it; a file that moved is found again through whichever side still has it.
public enum ProjectLogbook {
    public struct Enrolment: Sendable {
        public let entry: LogbookEntry
        public let isNew: Bool
        /// The file is another export of a session the Logbook has from its own (#465). Its columns may
        /// have other names, so the session's attribute mapping is not for it (#933).
        public var isOtherExport = false
    }

    /// A data file added to a project, as the logbook needs to know it: the car and driver are
    /// the project's details when they are filled in.
    public struct Request: Sendable {
        public var url: URL
        public var session: TelemetrySession
        public var importerID: String?
        public var circuitID: String?
        public var car: String
        public var driver: String
        /// The lines the project times the file in runs between (#552); `nil` for laps, or to
        /// take them from the file's own gates when it has a start and a finish.
        public var runLines: RunLines?
        /// The user chose `car` for it, in the question whose the file is (#841), so it is filed
        /// under that car — none, when they left it blank — and not under the car of the last
        /// session at the circuit, which they were never shown.
        public var carIsChosen: Bool
        /// The file timed as one added to the Logbook itself is, for one that has its laps
        /// from the Logbook. Without it, laps the file has not counted are looked for by its start gate alone.
        public var timed: TimedFile?

        public init(
            url: URL, session: TelemetrySession, importerID: String? = nil, circuitID: String? = nil,
            car: String = "", driver: String = "", runLines: RunLines? = nil, carIsChosen: Bool = false
        ) {
            self.runLines = runLines
            self.carIsChosen = carIsChosen
            self.url = url
            self.session = session
            self.importerID = importerID
            self.circuitID = circuitID
            self.car = car
            self.driver = driver
        }
    }

    /// The entry for the request's file: the existing one with the same bytes, or of the same
    /// drive read from another file (#465), else a new one saved now. Called through `file`, which
    /// finds a file the Logbook keeps as another logger of a session (#841) before this would take
    /// that session for the file's own.
    static func enter(_ request: Request, into logbook: Logbook) throws -> Enrolment {
        let url = request.url
        let (hash, _) = try LogbookEntry.hash(of: url)
        if let existing = logbook.entry(forContentHash: hash) { return Enrolment(entry: existing, isNew: false) }
        let importer = request.importerID ?? (try? FormatDetector.detect(url))?.id ?? "unknown"
        let previous = request.circuitID.flatMap { id in logbook.entries().first { $0.circuitID == id } }
        var entry = try LogbookEntry.make(
            session: request.session, file: url, importerID: importer, circuitID: request.circuitID,
            car: request.car.isEmpty && !request.carIsChosen ? previous?.car ?? "" : request.car,
            driver: request.driver.isEmpty ? request.session.info.driverName ?? previous?.driver : request.driver)
        if let twin = logbook.entry(sameSessionAs: entry) {
            return Enrolment(entry: twin, isNew: false, isOtherExport: true)
        }
        // The project read it through a chain of its own (#931). The entry says which, so its figures are
        // due and the Logbook reads them in the background: here, on the way into a video, a second
        // reading of a long log would hold the window up.
        // A point-to-point course is entered in runs (#552). The project's session may still be the
        // file's first reading, before its gates were applied, so the file is read again.
        if let lines = request.runLines ?? RunLines(request.session.lapGeometry) {
            var settings = entry.readingSettings(logbook.mappings().reading(for: entry))
            settings.lapLine = lines.start
            settings.runFinishLine = lines.finish
            if let session = try? ProjectCompiler.importData(at: url, settings: settings) {
                entry.readRuns(lines, of: session, among: logbook.entries())
            }
        } else if let timed = request.timed {
            timed.time(&entry)
        } else if entry.laps.isEmpty {
            // Nor were its laps timed by the start gate it recorded (#934), when it counted none.
            var settings = entry.readingSettings(logbook.mappings().reading(for: entry))
            let timed = FileTiming.byGate(of: request.session) { gate in
                settings.lapLine = gate
                return try? ProjectCompiler.importData(at: url, settings: settings)
            }
            if let timed {
                entry.readLaps(of: timed.session)
                entry.note(.file(sectors: SectorSpec()), of: timed.session)
            }
        }
        retimeAsRecorded(&entry, enteredWith: request.session, in: logbook)
        // Onto the day its date and circuit say, as a file added to the logbook itself is (#393).
        try logbook.assignDay(to: &entry)
        // What the car usually runs, when nothing says otherwise (#559).
        logbook.applyStartingSetup(to: &entry.conditions, car: entry.car)
        try logbook.save(entry)
        return Enrolment(entry: entry, isNew: true)
    }

    /// A video that resamples or smooths its positions times its laps on those, and the Logbook on the ones recorded
    /// (#935): the entry's are then read from its file once more, before they are bests and goals. Those of runs
    /// have been. Where the file cannot be read so the video's laps stay, and the figures are due.
    private static func retimeAsRecorded(
        _ entry: inout LogbookEntry, enteredWith session: TelemetrySession, in logbook: Logbook
    ) {
        guard session.positionsWorkedOn, !entry.isRuns, !entry.laps.isEmpty,
            let (read, timing) = LogbookReferences.loadTimed(
                entry, through: logbook.mappings(), tracks: ProjectCompiler.effectiveTrackLibrary),
            !entry.listsLaps(missingFrom: read)
        else { return }
        entry.readLaps(of: read)
        entry.note(timing, of: read)
    }

    /// Notes the project at `url` on each entry, once. Returns whether any entry was written, so
    /// a caller that asks every time the project is compiled reloads the Logbook only for news.
    @discardableResult
    public static func record(project url: URL, in entryIDs: [UUID], logbook: Logbook) -> Bool {
        let link = LogbookEntry.ProjectLink(path: url.path, name: url.deletingPathExtension().lastPathComponent)
        var written = false
        for id in entryIDs {
            guard var entry = logbook.entry(id: id), !entry.projects.contains(where: { $0.path == link.path }) else {
                continue
            }
            entry.projects.append(link)
            if (try? logbook.save(entry)) != nil { written = true }
        }
        return written
    }

    /// Notes an exported video on each entry, once.
    public static func record(export url: URL, in entryIDs: [UUID], logbook: Logbook) {
        let link = LogbookEntry.ProjectLink(path: url.path, name: url.lastPathComponent)
        for id in entryIDs {
            guard var entry = logbook.entry(id: id), !entry.exports.contains(where: { $0.path == link.path }) else {
                continue
            }
            entry.exports.append(link)
            try? logbook.save(entry)
        }
    }

    /// Where the entry's file is now, when the project's own path no longer resolves; `nil` when
    /// the logbook has lost it too.
    public static func relinkedURL(for entryID: UUID, logbook: Logbook) -> URL? {
        logbook.entry(id: entryID)?.resolveFile()
    }

    /// The other way round: the project still has the file and the entry does not; the entry
    /// learns the new place. Returns whether anything was written.
    @discardableResult
    public static func relink(entryID: UUID, to url: URL, logbook: Logbook) -> Bool {
        guard var entry = logbook.entry(id: entryID), entry.resolveFile() == nil,
            FileManager.default.fileExists(atPath: url.path)
        else { return false }
        entry.file.path = url.path
        entry.file.bookmark =
            (try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        try? logbook.save(entry)
        return true
    }
}
