import Foundation
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Another logger's file on a session, by its bytes: the same file may be on two (#936).
struct SessionLogger: Hashable {
    var session: UUID
    var contentHash: String

    init(_ file: LogbookEntry.SourceFile, of entry: LogbookEntry) {
        (session, contentHash) = (entry.id, file.contentHash)
    }
}

/// What this run knows of the sessions' other loggers beside what is kept on them (#936): which are being read, what
/// each can be lined up by, and what came of the last try.
@MainActor @Observable final class SessionLoggers {
    /// Why a file chosen in Add Logger File… is not on the session, for the window's alert.
    struct Problem {
        var title: String
        var words: String
    }

    /// The channels Line Up with… offers for a file, or why none.
    struct Choices {
        /// The reading both files were read with, its own file's path and the logger's: another is looked for again.
        var basis: Basis
        var result: Offer
    }

    enum Offer {
        case roles([ChannelRole])
        case nothing(LoggerMatching.Outcome)

        /// Whether it is so for as long as the files are these, not only while one cannot be read.
        var isLasting: Bool {
            switch self {
            case .roles, .nothing(.nothingShared): true
            case .nothing: false
            }
        }
    }

    struct Basis: Hashable {
        var readingKey: String
        var paths: [String]
    }

    /// The files being read for a session it is not on yet, by session.
    fileprivate(set) var adding: [UUID: [String]] = [:]
    fileprivate(set) var liningUp: Set<SessionLogger> = []
    fileprivate(set) var choices: [SessionLogger: Choices] = [:]
    /// What the last try came to, when it changed nothing.
    fileprivate(set) var failed: [SessionLogger: LoggerMatching.Outcome] = [:]
    var problem: Problem?
    /// The file being lined up by hand, in its sheet.
    var byHand: LoggerByHandRequest?
    /// Line-ups taken from a video while the Logbook had no window to undo them in.
    var waitingForUndo: [LineUpStep] = []
}

// MARK: - A session's other loggers, lined up with its file (#936)

extension LogbookModel {
    /// **Add Logger File…**: keeps the file at `url` with the session as another of its loggers, lined up when the match
    /// leaves no doubt, all as one step of Undo. A file that cannot be is not kept, and the window says why.
    func addLogger(at url: URL, to id: UUID, undo: UndoManager?) async {
        guard let entry = entry(id: id) else { return }
        let name = url.lastPathComponent
        loggers.adding[id, default: []].append(name)
        defer {
            loggers.adding[id]?.removeAll { $0 == name }
            if loggers.adding[id]?.isEmpty == true { loggers.adding[id] = nil }
        }
        let (session, reading) = (await session(for: entry), mappings.reading(for: entry))
        let logbook = AppLogbook.shared
        let result = await Task.detached(priority: .userInitiated) {
            () -> Swift.Result<ProjectLogbook.LoggerToAdd, any Error> in
            Swift.Result {
                try ProjectLogbook.loggerToAdd(
                    at: url, to: entry, session: session, as: reading, logbook: logbook)
            }
        }.value
        switch result {
        case .success(let logger):
            edit(LogbookEditName.addingFurtherFile(named: name), undo: undo) {
                try $0.addFurtherFile(logger.file, to: id)
            }
            // Removed meanwhile, or the Logbook could not be written.
            guard let kept = self.entry(id: id)?.furtherFile(contentHash: logger.file.contentHash) else {
                loggers.problem = .init(
                    title: "“\(name)” Was Not Added", words: "The session is not in the Logbook any more.")
                return
            }
            note(logger.outcome, for: SessionLogger(kept, of: entry))
            announce(kept, outcome: logger.outcome)
        case .failure(let error):
            loggers.problem = .init(title: "“\(name)” Was Not Added", words: Self.words(for: error, title: title(of:)))
        }
    }

    private func title(of entry: LogbookEntry) -> String { EditorModel.sessionTitle(entry) }

    private static func words(for error: any Error, title: (LogbookEntry) -> String) -> String {
        guard let refusal = error as? ProjectLogbook.LoggerRefusal else { return "The file could not be read." }
        return switch refusal {
        case .isTheSessions: "It is this session’s own file."
        case .isKeptAlready: "It is one of this session’s other loggers already."
        case .isASession(let other):
            "The Logbook has it as a session of its own: \(title(other)). Remove that session from the Logbook first, "
                + "then add the file here."
        case .isKeptWith(let other):
            "It is kept with another session: \(title(other)). Remove it from that session first, then add it here."
        case .notRead: "It is not a data file the app can read."
        }
    }

    /// Lines another logger's file up with the session it is on: by `role`, which the driver chose, else by itself,
    /// for one just added. One step of Undo when that changed anything; otherwise its row says why it did not.
    func lineUpLogger(_ contentHash: String, of id: UUID, by role: ChannelRole? = nil, undo: UndoManager?) async {
        guard let entry = entry(id: id), let file = entry.furtherFile(contentHash: contentHash) else { return }
        let key = SessionLogger(file, of: entry)
        guard loggers.liningUp.insert(key).inserted else { return }
        defer { loggers.liningUp.remove(key) }
        loggers.failed[key] = nil
        let (session, reading) = (await session(for: entry), mappings.reading(for: entry))
        let outcome = await Task.detached(priority: .userInitiated) { () -> LoggerMatching.Outcome in
            switch LoggerMatching.read(file, with: session, as: reading) {
            case .read(let matching): role.map(matching.by) ?? matching.unasked()
            case .notRead(let why): why
            }
        }.value
        // Taken off the session while it was being read.
        guard self.entry(id: id)?.furtherFile(contentHash: contentHash) != nil else { return }
        if let lineUp = outcome.lineUp { setLineUp(lineUp, of: file, on: id, undo: undo) }
        note(outcome, for: key)
        if let now = self.entry(id: id)?.furtherFile(contentHash: contentHash) { announce(now, outcome: outcome) }
    }

    /// Both files, for the sheet that lines them up by hand; why not when one cannot be read.
    func readBoth(_ request: LoggerByHandRequest) async -> LoggerMatching.Read {
        let (session, reading) = (await session(for: request.entry), mappings.reading(for: request.entry))
        return await Task.detached(priority: .userInitiated) {
            LoggerMatching.read(request.file, with: session, as: reading)
        }.value
    }

    /// Keeps where the driver placed the file, as one step of Undo; `false` when it could not be, as when the file has
    /// been taken off the session meanwhile.
    func lineUpLogger(_ request: LoggerByHandRequest, as lineUp: LoggerLineUp, undo: UndoManager?) -> Bool {
        let (id, hash) = (request.entry.id, request.file.contentHash)
        setLineUp(lineUp, of: request.file, on: id, undo: undo)
        guard let kept = entry(id: id)?.furtherFile(contentHash: hash), kept.lineUp == lineUp else { return false }
        note(.linedUp(lineUp), for: SessionLogger(request.file, of: request.entry))
        announce(kept, outcome: .linedUp(lineUp))
        return true
    }

    /// Clear Line-Up: the file stays with the session and is not read with it.
    func clearLineUp(of file: LogbookEntry.SourceFile, on id: UUID, undo: UndoManager?) {
        loggers.failed = loggers.failed.filter { $0.key.session != id || $0.key.contentHash != file.contentHash }
        setLineUp(nil, of: file, on: id, undo: undo)
    }

    private func setLineUp(
        _ lineUp: LoggerLineUp?, of file: LogbookEntry.SourceFile, on id: UUID, undo: UndoManager?
    ) {
        let name = URL(fileURLWithPath: file.path).lastPathComponent
        let edit = lineUp == nil ? LogbookEditName.clearingLineUp : LogbookEditName.liningUpFurtherFile(named: name)
        self.edit(edit, undo: undo) { try $0.lineUpFurtherFile(contentHash: file.contentHash, of: id, as: lineUp) }
    }

    /// Looks for the channels the file can be lined up by, for its menu, unless they are known. Waits a moment first,
    /// so that going through the sessions does not read the files of each.
    func findChoices(for file: LogbookEntry.SourceFile, of entry: LogbookEntry) async {
        let (key, basis) = (SessionLogger(file, of: entry), loggerBasis(for: file, of: entry))
        // A file that was gone may be back.
        if let known = loggers.choices[key], known.basis == basis, known.result.isLasting { return }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let (session, reading) = (await session(for: entry), mappings.reading(for: entry))
        guard !Task.isCancelled else { return }
        let result = await offMainThread { () -> SessionLoggers.Offer? in
            guard !Task.isCancelled else { return nil }
            switch LoggerMatching.read(file, with: session, as: reading) {
            case .read(let matching): return matching.roles.isEmpty ? .nothing(.nothingShared) : .roles(matching.roles)
            case .notRead(let why): return .nothing(why)
            }
        }
        guard let result, !Task.isCancelled else { return }
        loggers.choices[key] = .init(basis: basis, result: result)
    }

    /// What the choices of a file rest on: the mapping and the processing, but not how any logger is lined up.
    func loggerBasis(for file: LogbookEntry.SourceFile, of entry: LogbookEntry) -> SessionLoggers.Basis {
        .init(readingKey: mappings.reading(for: entry).withoutLoggers.key, paths: [entry.file.path, file.path])
    }

    private func note(_ outcome: LoggerMatching.Outcome, for key: SessionLogger) {
        loggers.failed[key] = outcome.reason == nil ? nil : outcome
    }

    /// Said aloud: the row is seldom where VoiceOver is when a long file has been read.
    private func announce(_ file: LogbookEntry.SourceFile, outcome: LoggerMatching.Outcome) {
        let name = URL(fileURLWithPath: file.path).lastPathComponent
        let words = file.lineUpWords(after: outcome.reason == nil ? nil : outcome)
        AccessibilityNotification.Announcement("\(name): \(words)").post()
    }
}
