import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The session of the Logbook whose file the Attributes window reads, for what the file offers and
/// what its import came to (#932). A day's log takes seconds to read and longer to measure (#973), so
/// both are done off the main thread, once for a file however often the window changes level, and the
/// window draws from what is kept here.
@MainActor @Observable final class AttributeSample {
    enum State: Equatable {
        /// There is no session to read: a car nobody has driven yet, or an empty Logbook.
        case none
        case reading
        /// No file of the sessions asked for is where it was.
        case missing
        /// The file is there and could not be read.
        case unreadable
        case ready
    }

    private(set) var state: State = .none
    /// The session read, or the first of those whose files are missing.
    private(set) var entry: LogbookEntry?
    /// What its file offers with no mapping at all: what "from the data" means.
    private(set) var columns = AttributeColumns()
    /// The session through the mapping in force for it, for the import report. `nil` while it is
    /// read, or when the mapping keeps it from being read.
    private(set) var session: TelemetrySession?
    /// What is said of its channels with no names, with the mapping in force.
    private(set) var notice: String?

    nonisolated private struct File: Hashable, Sendable {
        var id: UUID
        var file: LogbookEntry.SourceFile
    }

    nonisolated private struct Measured: Sendable {
        var columns: AttributeColumns
        /// As it was read for them, until the model has had the use of it.
        var session: TelemetrySession?
    }

    /// Every file measured since the window opened.
    @ObservationIgnored private let files = ReadOnce<File, Measured>()
    /// And every other logger's, by its bytes.
    @ObservationIgnored private let loggers = ReadOnce<String, AttributeColumns>()
    /// The session in force, while the model reads it. It reads until what it has is what is in force, so
    /// whoever asks meanwhile waits for that rather than have the file read a second time beside it.
    @ObservationIgnored private var inForce: (id: UUID, task: Task<TelemetrySession?, Never>)?

    /// Reads the first of `candidates` whose file is there.
    func read(_ candidates: [LogbookEntry], model: LogbookModel) async {
        // Nothing to read at this level, a video's or one that has gone: a reading under way goes on, for
        // the one the driver came from.
        guard let first = candidates.first else { return show(.none, entry: nil) }
        // The one session asked for may be on a volume to mount; a car's others are not worth one each.
        let mounting = candidates.count == 1
        let found = await offMainThread { () -> LogbookEntry? in
            for candidate in candidates {
                if Task.isCancelled { return nil }
                if candidate.resolveFile(mounting: mounting) != nil { return candidate }
            }
            return nil
        }
        guard !Task.isCancelled else { return }
        guard let found else {
            files.stop(except: File(id: first.id, file: first.file))
            return show(.missing, entry: first)
        }
        let key = File(id: found.id, file: found.file)
        files.stop(except: key)
        if entry?.id != found.id || state != .ready { show(.reading, entry: found) }
        entry = found
        guard let own = await measure(found, key: key, model: model) else {
            if !Task.isCancelled { show(.unreadable, entry: found) }
            return
        }
        let columns = await adding(found.linedUpFiles, to: own)
        guard !Task.isCancelled else { return }
        let session = await session(of: found, model: model)
        let notice = await offMainThread { () -> String? in
            Task.isCancelled ? nil : session.flatMap { UnnamedChannels.notice(for: $0) }
        }
        guard !Task.isCancelled else { return }
        self.columns = columns
        self.session = session
        self.notice = notice
        state = .ready
    }

    /// The window closed: nothing more is read for it. The part of a reading under way is finished.
    func stop() {
        files.stop()
        loggers.stop()
    }

    /// `own`, with the columns of the loggers read with that file (#936): the mapping is for all of them.
    private func adding(_ others: [LogbookEntry.SourceFile], to own: AttributeColumns) async -> AttributeColumns {
        var columns = own
        for logger in others where !Task.isCancelled {
            if let more = await measure(logger) { columns.add(more) }
        }
        return columns
    }

    /// What another logger's file offers with no mapping; `nil` when it is gone or cannot be read.
    private func measure(_ logger: LogbookEntry.SourceFile) async -> AttributeColumns? {
        await loggers.value(for: logger.contentHash) {
            guard case .read(let session) = LogbookReferences.logger(logger, as: .asInTheFile) else { return nil }
            let name = URL(fileURLWithPath: logger.path).lastPathComponent
            return AttributeColumns(measuringLogger: session, named: name)
        }
    }

    private func measure(_ entry: LogbookEntry, key: File, model: LogbookModel) async -> AttributeColumns? {
        let tracks = TrackLibrary.app
        // One already read with no mapping and no processing is the data's own.
        let known = model.sessions[entry.id].flatMap { $0.readingKey.isEmpty ? $0 : nil }
        let measured = await files.value(for: key) {
            guard let session = known ?? LogbookReferences.load(entry, as: .asInTheFile, tracks: tracks)
            else { return nil }
            return Measured(columns: AttributeColumns(measuring: session), session: session)
        }
        guard let measured else { return nil }
        if let session = measured.session {
            model.keepUnmapped(session, of: entry.id)
            files.keep(Measured(columns: measured.columns), for: key)
        }
        return measured.columns
    }

    private func session(of entry: LogbookEntry, model: LogbookModel) async -> TelemetrySession? {
        if let inForce, inForce.id == entry.id { return await inForce.task.value }
        let task = Task { await model.session(for: entry) }
        inForce = (entry.id, task)
        let session = await task.value
        if inForce?.task == task { inForce = nil }
        return session
    }

    private func show(_ state: State, entry: LogbookEntry?) {
        self.state = state
        self.entry = entry
        columns = AttributeColumns()
        session = nil
        notice = nil
    }
}
