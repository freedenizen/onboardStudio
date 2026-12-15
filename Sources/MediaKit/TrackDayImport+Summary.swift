import Foundation
import ProjectModel

extension TrackDayImport {
    /// The report's first line: "9 sessions added, 3 of them from camera recordings with no logger
    /// session, 9 clips added, 1 session already in the logbook, 2 not read."
    ///
    /// The sessions counted are the ones the logbook's table then shows. A recording that matched
    /// no logger session is read as a session of its own, and was counted as a clip alone: the
    /// line said six sessions and the table had nine (#665). `chosenDay` is the day the files were
    /// added to, when one was chosen first: a session that went on another day is said to have
    /// (#456) — a recording read as a session of its own among them, which the line used to leave
    /// out, so that it said some had gone elsewhere when all had (#752).
    ///
    /// Clips added are counted apart from clips already on their day, and a batch that added
    /// nothing says so in a sentence of its own (#757): "0 sessions added, 7 clips, 9 already in
    /// the logbook" read as seven clips added to a folder that was all there already. `stopped` is
    /// how many of how many files were read before the reading was stopped; the files not reached
    /// have no line, and the report ends by saying how to add them (#793): only the user guide
    /// said that adding the same files again adds the rest. Stopped during the last file, it says
    /// every file was read (#845). `folders`: what was chosen was folders only, so an empty
    /// report is about what they held, not about files (#895).
    public static func summary(
        of reports: [Report], chosenDay: UUID?, stopped: (read: Int, of: Int)? = nil, folders: Int = 0
    ) -> String {
        let line = firstLine(of: reports, chosenDay: chosenDay, stopped: stopped, folders: folders)
        guard let stopped, stopped.read < stopped.of else { return line }
        return line + " "
            + (stopped.read == 0
                ? "Add the same files again to read them."
                : "Add the same files again to add the rest; what is in already is not added twice.")
    }

    private static func firstLine(
        of reports: [Report], chosenDay: UUID?, stopped: (read: Int, of: Int)?, folders: Int
    ) -> String {
        let prefix = stopped.map(stoppedSentence) ?? ""
        guard !reports.isEmpty else { return nothingRead(stopped: stopped != nil, folders: folders) }
        let added = reports.filter(\.isAdded).count
        let fromClips = reports.filter(\.madeSession).count
        let skipped = reports.filter(\.isAlreadyThere).count
        let clipsAdded = reports.filter(\.isNewClip).count
        let clipsThere = reports.filter(\.isClip).count - clipsAdded
        let leftOut = reports.filter(\.isWaiting).count
        let notRead = reports.count - added - skipped - clipsAdded - clipsThere - leftOut
        var there: [String] = []
        if skipped > 0 { there.append(count(skipped, "session")) }
        if clipsThere > 0 { there.append(count(clipsThere, "clip")) }
        guard added + fromClips > 0 || clipsAdded > 0 else {
            // Nothing new: said first, then what was there already and what was not read.
            var others: [String] = []
            if leftOut > 0 { others.append("\(count(leftOut, "file")) left out") }
            if notRead > 0 { others.append("\(count(notRead, "file")) not read") }
            guard !there.isEmpty else { return prefix + "Nothing was added: " + others.joined(separator: ", ") + "." }
            let were = skipped + clipsThere == 1 ? "was" : "were"
            let rest = others.isEmpty ? "" : " " + sentence(others.joined(separator: ", ")) + "."
            return prefix + "Nothing new was added: \(there.joined(separator: " and ")) \(were) already in the logbook."
                + rest
        }
        var parts = sessionsAdded(in: reports, chosenDay: chosenDay)
        if clipsAdded > 0 { parts.append("\(count(clipsAdded, "clip")) added") }
        if !there.isEmpty { parts.append("\(there.joined(separator: " and ")) already in the logbook") }
        if leftOut > 0 { parts.append("\(leftOut) left out") }
        if notRead > 0 { parts.append("\(notRead) not read") }
        return prefix + sentence(parts.joined(separator: ", ")) + "."
    }

    /// How many folders were chosen, when nothing but folders was: their report speaks of folders
    /// (#895). A package — a project, an app — is a file to the driver, as Finder shows it.
    public static func chosenFolders(_ urls: [URL]) -> Int {
        let packages: Set<String> = [ProjectLocation.packageExtension, ProjectLocation.legacyPackageExtension]
        let folders = urls.filter { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return values?.isDirectory == true && values?.isPackage != true
                && !packages.contains(url.pathExtension.lowercased())
        }
        return folders.count == urls.count ? folders.count : 0
    }

    /// The report of a reading that found nothing to read. An empty folder was answered as if it
    /// held files (#895).
    private static func nothingRead(stopped: Bool, folders: Int) -> String {
        if stopped { return "Stopped before any file was read. Nothing was added." }
        let what = "no file this app reads: no logger's data and no camera video."
        if folders == 1 { return "That folder holds " + what }
        if folders > 1 { return "Those folders hold " + what }
        return "Nothing in those files that this app reads."
    }

    /// "9 sessions added, 3 of them on their own days, 3 of them from camera recordings with no
    /// logger session": nothing when no session was added.
    private static func sessionsAdded(in reports: [Report], chosenDay: UUID?) -> [String] {
        let fromClips = reports.filter(\.madeSession).count
        let sessions = reports.filter(\.isAdded).count + fromClips
        guard sessions > 0 else { return [] }
        var parts = ["\(count(sessions, "session")) added"]
        let elsewhere =
            chosenDay.map { chosen in reports.compactMap(\.addedEntry).filter { $0.trackDayID != chosen }.count } ?? 0
        if elsewhere > 0 {
            let days = elsewhere == 1 ? "its own day" : "their own days"
            parts.append(elsewhere == sessions ? "on \(days)" : "\(elsewhere) of them on \(days)")
        }
        if fromClips > 0 {
            let recordings = fromClips == 1 ? "a camera recording" : "camera recordings"
            let whose = fromClips == sessions ? "" : "\(fromClips) of them "
            parts.append("\(whose)from \(recordings) with no logger session")
        }
        return parts
    }

    /// "Stopped after 3 of 20 files. " — or, stopped during the last file, that every file was
    /// read all the same (#845): the report said nothing of the Stop pressed.
    private static func stoppedSentence(_ stopped: (read: Int, of: Int)) -> String {
        guard stopped.read < stopped.of else {
            return stopped.of == 1
                ? "Stopped after the file was read: nothing was skipped. "
                : "Stopped after all \(stopped.of) files were read: nothing was skipped. "
        }
        return "Stopped after \(stopped.read) of \(stopped.of) file\(stopped.of == 1 ? "" : "s"). "
    }

    private static func count(_ number: Int, _ noun: String) -> String { "\(number) \(noun)\(number == 1 ? "" : "s")" }

    /// Its first letter in capitals: "left out" opens a sentence of its own.
    private static func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// How many files `run` reads of `urls`: a recording in chapters is one.
    public static func fileCount(of urls: [URL]) -> Int {
        let found = files(in: urls)
        return found.filter { !ClipMatcher.isClip($0) }.count
            + CameraChapters.group(found.filter(ClipMatcher.isClip)).count
    }

    /// What the reading is doing that takes a while (#820): the sheet sat at "Reading 15 of
    /// 15" with a full bar for a minute, saying nothing of it.
    public enum Stage: Sendable, Equatable {
        /// Reading the file: what it is, and whether the logbook has it.
        case file
        /// A recording that matched no logger session, read for its own GPS as a session of
        /// its own: the whole video is read through, minutes of footage.
        case videoGPS
        /// Every file is read; those that waited for a second file of their day are being
        /// put on one (#655).
        case filing
    }

    /// Where a batch has got to, for a progress bar that knows its total (#665): the file being
    /// read is `index + 1` of `count`. A recording in chapters is one.
    public struct Step: Sendable, Equatable {
        public var index: Int
        public var count: Int
        public var name: String
        public var kind: Stage

        public init(index: Int, count: Int, name: String, kind: Stage = .file) {
            self.index = index
            self.count = count
            self.name = name
            self.kind = kind
        }

        /// The same file, or the end of the files, now doing `kind`.
        public func entering(_ kind: Stage) -> Step {
            var step = self
            step.kind = kind
            if kind == .filing { step.index = count }
            return step
        }

        /// "Reading 3 of 20: session_3.csv…"
        public var sentence: String {
            switch kind {
            case .file: "Reading \(index + 1) of \(count): \(name)…"
            case .videoGPS:
                "Reading \(index + 1) of \(count): no session was logged during \(name), so its own GPS is read…"
            case .filing: "Putting the files read on their days…"
            }
        }

        /// How far through, as a bar shows it: the files before this one, while a file is read;
        /// `nil`, a bar that only says it is busy, while a whole video is read or the files are
        /// filed, which take as long as they take whatever the count says.
        public var fraction: Double? {
            kind == .file ? Double(index) / Double(max(count, 1)) : nil
        }
    }

    /// Told what the file in hand is doing, from deep in the reading (`run`'s `stage`).
    @TaskLocal static var told: (@Sendable (Stage) -> Void)?

    static func tell(_ kind: Stage) { told?(kind) }
}
