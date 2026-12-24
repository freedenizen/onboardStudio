import Foundation
import Importers
import ProjectModel
import TelemetryKit

/// A track day into the logbook (#346): every recognised telemetry file and every camera clip with
/// embedded GPS among the files and folders given becomes an entry; a file already there (same
/// bytes) is skipped, and so is a session already there from another file (#465: the same drive
/// exported in a second format); each file gets a line in the user's words. A file that is not
/// from the day chosen for it can be kept back until the user says where it goes (#456).
public enum TrackDayImport {
    public enum Outcome: Sendable, Equatable {
        case added(LogbookEntry)
        case alreadyThere(LogbookEntry)
        /// The drive is in the logbook from another file — another export format (#465).
        case sameSession(LogbookEntry)
        case notRecognised
        case noData
        case failed(String)
        /// A camera clip kept on the day (#394), with the session it was matched to, if any.
        case clip(ClipRecord, session: LogbookEntry?)
        case clipAlreadyThere(ClipRecord)
        /// A video this app exported from the session's project (#468): not a camera recording.
        case ownExport(LogbookEntry)
        /// Read for a chosen day and not from it (#456): not in the logbook until `place` is told
        /// where.
        case waiting(Stray)
    }

    public struct Report: Sendable {
        public let url: URL
        public let outcome: Outcome
        /// The day the session was put on when none was chosen (#393): "23 Aug 2026 · Sonoma".
        public let dayLabel: String?
        /// What the chosen day decided for a session added to it (#456): its circuit when the
        /// file had none, its date in spite of the file's. Said in the line, after the session.
        public let notes: [String]
        /// The recording matched no session and was read as one of its own (#394): the session
        /// in `.clip` is new with this file, and counts among the sessions added (#665).
        public let madeSession: Bool
        /// How a recording is lined up with its session (#928); `nil` for one with no session, and
        /// for a file that is not a recording.
        public let placement: ClipRecord.Placement?

        /// `clipSession`: the session of a recording that was on its day already, which its outcome
        /// does not name.
        public init(
            url: URL, outcome: Outcome, dayLabel: String? = nil, notes: [String] = [], madeSession: Bool = false,
            clipSession: LogbookEntry? = nil
        ) {
            self.url = url
            self.outcome = outcome
            self.dayLabel = dayLabel
            self.notes = notes
            self.madeSession = madeSession
            switch outcome {
            case .clip(let clip, let session?): placement = madeSession ? .ownSession : clip.placement(in: session)
            case .clipAlreadyThere(let clip): placement = clipSession.map { clip.placement(in: $0) }
            default: placement = nil
            }
        }

        /// "; lined up by the camera's clock (GoPro GPS clock)", to end a recording's line. One not
        /// lined up yet says when it will be: nothing is matched while files are added.
        private var linedUp: String {
            guard let placement else { return "" }
            let later = placement == .notLinedUp ? ": its sound and movement are matched when you first watch it" : ""
            return "; \(placement.phrase)\(later)"
        }

        /// The session this file put in the logbook: its own, or the one a recording with no
        /// logger session was read as.
        public var addedEntry: LogbookEntry? {
            switch outcome {
            case .added(let entry): entry
            case .clip(_, let session): madeSession ? session : nil
            default: nil
            }
        }

        public var isAdded: Bool { if case .added = outcome { return true } else { return false } }
        /// The session was in the logbook already: this file, or the same drive from another.
        public var isAlreadyThere: Bool {
            switch outcome {
            case .alreadyThere, .sameSession: true
            default: false
            }
        }
        public var isClip: Bool {
            switch outcome {
            case .clip, .clipAlreadyThere: true
            default: false
            }
        }
        /// A recording put on its day by this file, rather than found there already (#757).
        public var isNewClip: Bool { if case .clip = outcome { return true } else { return false } }
        /// Kept back until the user says where it goes (#456).
        public var isWaiting: Bool { if case .waiting = outcome { return true } else { return false } }

        /// "session_3.csv — added: Sonoma, 12 laps, best 1:56.88", and ", in 23 Aug 2026 · Sonoma"
        /// when the day was found for it rather than chosen.
        public var line: String {
            let name = url.lastPathComponent
            switch outcome {
            case .added(let entry):
                let day = dayLabel.map { ", in \($0)" } ?? ""
                let noted = notes.isEmpty ? "" : " (\(notes.joined(separator: "; ")))"
                // Poor positions are worth knowing before reading a brake point from them (#555).
                let rated = entry.gps?.rated(with: .app)
                let gps = rated.flatMap { $0.rating == .good ? nil : ", GPS \($0.rating.title.lowercased())" } ?? ""
                return "\(name) — added: \(Self.describe(entry))\(gps)\(day)\(noted)"
            case .alreadyThere(let entry): return "\(name) — already in the logbook as \(Self.describe(entry))"
            case .sameSession(let entry):
                let file = URL(fileURLWithPath: entry.file.path).lastPathComponent
                return "\(name) — the same session as \(file), already in the logbook: \(Self.describe(entry))"
            // Which files it does read, from the importers' own names (#820).
            case .notRecognised: return "\(name) — not a data file this app reads; \(FormatDetector.formatsInBrief())"
            case .noData: return "\(name) — no position or laps in it"
            case .failed(let reason): return "\(name) — could not be read: \(reason)"
            case .clip(let clip, let session):
                let span = ClipMatcher.describe(clip)
                let what = span.isEmpty ? "video" : "video, \(span)"
                // With the time it began: two sessions of a day differed only in their laps (#665).
                if let session, madeSession {
                    let own = Self.describe(session, time: true)
                    return
                        "\(name) — \(what): no logger session at that time, so a session of its own: \(own)\(linedUp)"
                }
                if let session, clip.matchedBy == .onlySessionWithoutClip {
                    // Its clock was said to be wrong (#757): not matched by it.
                    let only = Self.describe(session, time: true)
                    return "\(name) — \(what): its clock said another day, so it goes with the one session of "
                        + "this day that had no video: \(only)\(linedUp)"
                }
                if let session {
                    return "\(name) — \(what): goes with the session \(Self.describe(session, time: true))\(linedUp)"
                }
                if !notes.isEmpty {
                    return "\(name) — \(what): \(notes.joined(separator: "; ")); assign it under Clips on the day"
                }
                return "\(name) — \(what): no session at that time; assign it under Clips on the day"
            case .clipAlreadyThere: return "\(name) — video already on the day\(linedUp)"
            case .ownExport(let entry):
                return "\(name) — not added: a video exported from \(Self.describe(entry)), not a recording"
            case .waiting(let stray): return "\(name) — not added yet: \(stray.reason)"
            }
        }

        /// "Sonoma, Aug 23, 2026, 12 laps, best 1:56.88"; with `time`, the date says when the
        /// session began, which is what tells two sessions of one day apart. A session in runs
        /// counts runs, as the Logbook calls them (#845), and a straight-line log says what was
        /// timed: "2 standing starts and 2 stops timed".
        public static func describe(_ entry: LogbookEntry, time: Bool = false) -> String {
            var parts = [entry.circuitTitle]
            if let date = entry.date {
                parts.append(date.formatted(date: .abbreviated, time: time ? .shortened : .omitted))
            }
            let noun = entry.isRuns ? "run" : "lap"
            if entry.laps.isEmpty, entry.measuresPerformanceInForce, let performance = entry.performance {
                parts.append(measured(performance))
            } else {
                let count = entry.completeLapCount
                parts.append(entry.laps.isEmpty ? "no \(noun)s" : "\(count) \(noun)\(count == 1 ? "" : "s")")
            }
            if let best = entry.bestLap { parts.append("best \(TimeParsing.lapTimeString(best))") }
            return parts.joined(separator: ", ")
        }

        /// What a straight-line log's measuring found: its standing starts and its stops, each stop
        /// once though it is timed from both braking speeds.
        static func measured(_ performance: PerformanceRuns.Result) -> String {
            let starts = performance.attempts.count
            let stops = Set(performance.stops.map { ($0.end * 10).rounded() }).count
            guard starts > 0 || stops > 0 else { return "no standing starts or stops found" }
            let found = [
                starts > 0 ? "\(starts) standing start\(starts == 1 ? "" : "s")" : nil,
                stops > 0 ? "\(stops) stop\(stops == 1 ? "" : "s")" : nil,
            ]
            return found.compactMap { $0 }.joined(separator: " and ") + " timed"
        }
    }

    /// What a folder is searched for: every importer's extensions, and camera clips.
    public static let fileExtensions: Set<String> = {
        var extensions = Set(FormatDetector.importers.flatMap { type(of: $0).fileExtensions.map { $0.lowercased() } })
        extensions.formUnion(["mp4", "mov", "360"])
        return extensions
    }()

    /// Folders opened recursively (packages and hidden files left alone), files kept when their
    /// extension is one the app reads, in name order. A folder is a folder whatever its name: one
    /// named `runs.d` or `2026.10.18` is opened as one without a dot is (#838); only a package —
    /// what Finder shows as a single file — is passed over.
    public static func files(in urls: [URL]) -> [URL] {
        var found: [URL] = []
        for url in urls {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue, !isPackage(url) {
                let enumerator = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let child = enumerator?.nextObject() as? URL {
                    let isFolder = (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                    if isFolder {
                        if isPackage(child) { enumerator?.skipDescendants() }
                        continue
                    }
                    if fileExtensions.contains(child.pathExtension.lowercased()) { found.append(child) }
                }
            } else if !isDirectory.boolValue, fileExtensions.contains(url.pathExtension.lowercased()) {
                found.append(url)
            }
        }
        return found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Packages the system may not know as packages where the app is not installed — a test run,
    /// the command line on another Mac — and that are never opened for their files.
    static let packageExtensions: Set<String> = [
        ProjectLocation.packageExtension, ProjectLocation.legacyPackageExtension,
    ]

    /// A directory that is a package (an app, a project, a library), not a folder to search.
    static func isPackage(_ url: URL) -> Bool {
        if packageExtensions.contains(url.pathExtension.lowercased()) { return true }
        return (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }

    /// Imports every file into `logbook`, onto `day` when one was chosen (#393), else each onto
    /// the day its date and circuit say (`Logbook.day(for:)`). `car` for the whole batch, else the
    /// day's, else the last session at the same circuit's car; `driver` likewise, else what the
    /// file says. With `strays: .kept`, a file that is not from the chosen day is read and kept
    /// back for `place` (#456). `progress` is told the index, the count and the file before each one.
    /// Cancelling the task stops the reading after the file in hand (#757): the reports are those
    /// of the files read, and the files not reached are left as they were. `stage` is told when the
    /// file in hand goes on to something long — a recording read for its own GPS — and when the
    /// files are read and the last are being filed (#820): those took the last minute of a day's
    /// folder under "Reading 15 of 15" and a full bar.
    public static func run(
        _ urls: [URL], into logbook: Logbook, tracks: TrackLibrary? = nil, car: String? = nil, driver: String? = nil,
        day: TrackDay? = nil, strays: Strays = .ontoTheDay, shortestSession: Double = TrackDayImport.shortestSession,
        progress: @Sendable (Int, Int, URL) -> Void = { _, _, _ in },
        stage: @escaping @Sendable (Stage) -> Void = { _ in }
    ) async -> [Report] {
        let batch = Batch(
            tracks: tracks, car: car, driver: driver, day: day, strays: strays, shortestSession: shortestSession)
        return await $told.withValue(stage) {
            await readAll(urls, into: logbook, batch: batch, progress: progress)
        }
    }

    private static func readAll(
        _ urls: [URL], into logbook: Logbook, batch: Batch, progress: @Sendable (Int, Int, URL) -> Void
    ) async -> [Report] {
        let day = batch.day
        let files = files(in: urls)
        let clips = CameraChapters.group(files.filter(ClipMatcher.isClip))
        let telemetry = files.filter { !ClipMatcher.isClip($0) }
        let count = telemetry.count + clips.count
        // With no day chosen, a file dated away from the rest waits to be asked about (#655).
        if day == nil, batch.strays == .kept {
            return await runApart(telemetry: telemetry, clips: clips, into: logbook, batch: batch, progress: progress)
        }
        var reports: [Report] = []
        for (index, url) in telemetry.enumerated() {
            // Stopped (#757): what was read stays, and the files not reached have no line.
            if Task.isCancelled { return reports }
            progress(index, count, url)
            reports.append(report(importOne(url, into: logbook, batch: batch), for: url, chosen: day, logbook: logbook))
            await Task.yield()
        }
        // The clips after the sessions, so a clip and its log in one batch pair up (#394).
        for (index, group) in clips.enumerated() {
            guard let first = group.first else { continue }
            if Task.isCancelled { return reports }
            progress(telemetry.count + index, count, first)
            let filed = await importClip(first, chapters: Array(group.dropFirst()), into: logbook, batch: batch)
            if wasStopped(filed) { return reports }
            reports.append(report(filed, for: first, chosen: day, logbook: logbook))
            await Task.yield()
        }
        return reports
    }

    /// A recording whose reading the stop broke off: not read, rather than one that could not be.
    static func wasStopped(_ filed: Filed) -> Bool {
        guard Task.isCancelled, case .failed = filed.outcome else { return false }
        return true
    }

    /// What one Add Track Day… was told: the track library to read lines from, the car and
    /// driver for every file, the day they go on when one was chosen, and what becomes of a file
    /// that is not from that day.
    struct Batch: Sendable {
        var tracks: TrackLibrary?
        var car: String?
        var driver: String?
        var day: TrackDay?
        var strays = Strays.ontoTheDay
        /// How long a recording with no laps must run to be read as a session of its own (#790).
        var shortestSession = TrackDayImport.shortestSession
    }

    /// How long, in seconds, a camera recording that matches no session and times no lap must run
    /// to be read as a session of its own (#790): shorter than the quickest lap anyone drives, it
    /// is a moment filmed — the grid, the pit lane — and is kept on its day as a clip, rather than
    /// counted among the day's sessions with no laps and no time.
    public static let shortestSession: Double = 30

    /// What became of one file, and whether a session added took the day's circuit for want of
    /// one of its own — which the entry alone cannot say.
    struct Filed: Sendable {
        var outcome: Outcome
        var tookDayCircuit = false
        /// A recording that matched no session was read as one of its own.
        var madeSession = false
        /// Said of a recording kept on the day with no session (#757): why, in the line.
        var notes: [String] = []
    }

    /// The report for an outcome: naming the day a session was put on when none was chosen, and
    /// saying what a chosen day decided for it (#456) — the circuit, or the date.
    static func report(_ filed: Filed, for url: URL, chosen day: TrackDay?, logbook: Logbook) -> Report {
        var label: String?
        var notes = filed.notes
        if case .added(let entry) = filed.outcome {
            if let day {
                if filed.tookDayCircuit { notes.append("no circuit recognised in the file, so the day's") }
                if let date = entry.date, TrackDay.startOfDay(date) != day.date {
                    notes.append("dated another day than this one")
                }
            } else if let id = entry.trackDayID {
                label = logbook.day(id: id)?.label
            }
        }
        var clipSession: LogbookEntry?
        if case .clipAlreadyThere(let clip) = filed.outcome {
            clipSession = clip.sessionID.flatMap { logbook.entry(id: $0) }
        }
        return Report(
            url: url, outcome: filed.outcome, dayLabel: label, notes: notes, madeSession: filed.madeSession,
            clipSession: clipSession)
    }
}
