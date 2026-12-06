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
    /// said that adding the same files again adds the rest.
    public static func summary(
        of reports: [Report], chosenDay: UUID?, stopped: (read: Int, of: Int)? = nil
    ) -> String {
        let line = firstLine(of: reports, chosenDay: chosenDay, stopped: stopped)
        guard let stopped, stopped.read < stopped.of else { return line }
        return line + " "
            + (stopped.read == 0
                ? "Add the same files again to read them."
                : "Add the same files again to add the rest; what is in already is not added twice.")
    }

    private static func firstLine(of reports: [Report], chosenDay: UUID?, stopped: (read: Int, of: Int)?) -> String {
        let prefix = stopped.map { "Stopped after \($0.read) of \($0.of) file\($0.of == 1 ? "" : "s"). " } ?? ""
        guard !reports.isEmpty else {
            return stopped == nil
                ? "Nothing in those files that this app reads." : "Stopped before any file was read. Nothing was added."
        }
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

    private static func count(_ number: Int, _ noun: String) -> String { "\(number) \(noun)\(number == 1 ? "" : "s")" }

    /// Its first letter in capitals: "left out" opens a sentence of its own.
    private static func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// How many files `run` reads of `urls`: a recording in chapters is one.
    public static func fileCount(of urls: [URL]) -> Int {
        let found = files(in: urls)
        return found.filter { !ClipMatcher.isClip($0) }.count
            + CameraChapters.group(found.filter(ClipMatcher.isClip)).count
    }

    /// Where a batch has got to, for a progress bar that knows its total (#665): the file being
    /// read is `index + 1` of `count`. A recording in chapters is one.
    public struct Step: Sendable, Equatable {
        public var index: Int
        public var count: Int
        public var name: String

        public init(index: Int, count: Int, name: String) {
            self.index = index
            self.count = count
            self.name = name
        }

        /// "Reading 3 of 20: session_3.csv…"
        public var sentence: String { "Reading \(index + 1) of \(count): \(name)…" }
    }
}
