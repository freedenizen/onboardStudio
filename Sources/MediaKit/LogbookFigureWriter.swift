import Foundation
import ProjectModel
import TelemetryKit

/// The one way figures read from a session's file in the background are written on it (#931): the file is
/// read away from the main actor, the entry is written on it, as every edit of the Logbook is, and only
/// if nothing the reading rested on has changed meanwhile — the mapping and the processing in force for the session, its
/// circuit's turns and line, the figures that were there. What was read is otherwise older than what the
/// Logbook has, and the file is read again.
@MainActor public final class LogbookFigureWriter {
    /// Puts what a file comes to on its entry, through the mappings and with the track library given it.
    /// Runs off the main actor.
    public typealias Read =
        @Sendable (inout LogbookEntry, LogbookMappings, TrackLibrary?) ->
        MappingReadingQueue.Outcome

    private let logbook: () -> Logbook
    private let mappings: () -> LogbookMappings
    private let tracks: () -> TrackLibrary?

    /// Each is asked for as it is at that moment, before and after a file is read.
    public init(
        logbook: @escaping () -> Logbook, mappings: @escaping () -> LogbookMappings,
        tracks: @escaping () -> TrackLibrary? = { nil }
    ) {
        self.logbook = logbook
        self.mappings = mappings
        self.tracks = tracks
    }

    /// What a reading of a session rests on, beside its file.
    private struct Basis: Equatable {
        var readingKey: String
        var turns: String?
        var lines: LapLines?
        /// Its circuit's line and sectors as they are now, which are not the ones noted on it when they were changed
        /// since (#934): a reading by the line before may not land over one by the line after.
        var circuitLine: LapLineSpec?
        var sectors: SectorSpec?
        /// Three equal parts are also those of a circuit that has none chosen, where a file's own gates count.
        var hasChosenSectors: Bool
    }

    private func basis(of entry: LogbookEntry) -> Basis {
        let tracks = tracks()
        let definition = tracks.flatMap { LogbookReferences.definition(for: entry, in: $0) }
        return Basis(
            readingKey: mappings().reading(for: entry).figuresKey, turns: definition?.turnsKey,
            lines: tracks.map { LogbookReferences.lapLines(for: entry, in: $0) },
            circuitLine: tracks.flatMap { LogbookReferences.circuitLine(for: entry, in: $0)?.line },
            sectors: definition?.sectors.cut, hasChosenSectors: definition?.hasChosenSectors == true)
    }

    /// What came of a reading.
    public struct Written: Sendable {
        public var outcome: MappingReadingQueue.Outcome
        /// The entry as the Logbook has it now; `nil` when it has none.
        public var entry: LogbookEntry?
        /// The lines its laps could be timed by when the file was read (#981), which may be others by the time
        /// the caller looks; `nil` without a track library.
        public var lines: LapLines?
        /// The entry as it was before this was written on it; `nil` when nothing was. For a step of Undo.
        public var replaced: LogbookEntry?
        /// Why what was read is not on the entry, when the file is not to blame: the outcome is then `.missing`.
        public var notWritten: NotWritten?
    }

    public enum NotWritten: Sendable {
        /// The session, its circuit or its mapping changed each time while the file was read.
        case overtaken
        /// The Logbook's own file could not be written.
        case notSaved
    }

    /// Reads the session `id` with `read` and writes what it says. `keepingModified` leaves the date of its
    /// last edit.
    ///
    /// One that keeps being overtaken, or that cannot be written, is answered as `.missing`: it is tried
    /// again at the next launch and not over and over in this one.
    ///
    /// Only figures are written, the laps staying the entry's, unless `withLaps`: for the driver who asked
    /// for the laps to be read again (`readLapsAgain`) or to be timed another way (#934). `also` is what else
    /// the driver changed with that, made on the entry as it is when it is written, read or not.
    @discardableResult
    public func write(
        _ id: UUID, keepingModified: Bool, withLaps: Bool = false, also: (inout LogbookEntry) -> Void = { _ in },
        _ read: @escaping Read
    ) async -> Written {
        var lines: LapLines?
        for _ in 0..<5 {
            guard let base = logbook().entry(id: id) else { return Written(outcome: .nothingToDo) }
            let (basis, mappings, tracks) = (basis(of: base), mappings(), tracks())
            lines = basis.lines
            let (figures, outcome) = await Task.detached(priority: .utility) {
                var figures = base
                let outcome = read(&figures, mappings, tracks)
                return (figures, outcome)
            }.value
            guard let latest = logbook().entry(id: id) else { return Written(outcome: .nothingToDo) }
            guard basis == self.basis(of: latest), latest.isRead(as: base) else { continue }
            var entry = withLaps ? latest.takingLaps(from: figures) : latest.takingFigures(from: figures)
            also(&entry)
            // Nothing read, or read and the same: its file is left as it is.
            guard entry != latest else { return Written(outcome: outcome, entry: latest, lines: lines) }
            guard (try? logbook().save(entry, keepingModified: keepingModified)) != nil else {
                return Written(outcome: .missing, entry: latest, lines: lines, notWritten: .notSaved)
            }
            return Written(outcome: outcome, entry: logbook().entry(id: id), lines: lines, replaced: latest)
        }
        return Written(outcome: .missing, entry: logbook().entry(id: id), lines: lines, notWritten: .overtaken)
    }
}

/// Reads again, one at a time, the sessions whose kept figures are from another mapping than the one in
/// force for them (#931): with no step of Undo, as the mapping was the edit. What a session's figures were
/// read with is kept on it, so stopping part-way loses nothing: the rest are due at the next launch.
@MainActor public final class LogbookMappingReader {
    private let writer: LogbookFigureWriter
    private let changed: (MappingReadingQueue) -> Void
    private let kept: (LogbookEntry) -> Void
    private let rested: () -> Void
    private var task: Task<Void, Never>?

    public private(set) var queue = MappingReadingQueue() {
        // Said only when there is something to say: views watch it.
        didSet { if queue != oldValue { changed(queue) } }
    }

    /// `changed` is told of every step of the count, `kept` of each session as it is after its turn, and
    /// `rested` when none is left.
    public init(
        writer: LogbookFigureWriter, changed: @escaping (MappingReadingQueue) -> Void = { _ in },
        kept: @escaping (LogbookEntry) -> Void = { _ in }, rested: @escaping () -> Void = {}
    ) {
        self.writer = writer
        self.changed = changed
        self.kept = kept
        self.rested = rested
    }

    /// The Logbook or a mapping may have changed: those of `entries` that are due now are read, beside
    /// what is being read already. One whose file is not there is looked for once by this reader; one
    /// whose file is there and cannot be read says so on itself, and is left until its mapping changes.
    public func read(_ entries: [LogbookEntry], through mappings: LogbookMappings, tracks: TrackLibrary? = nil) {
        let due = LogbookReferences.dueForMapping(in: entries, through: mappings, tracks: tracks)
        let keys = mappings.figuresKeys(of: entries.filter { $0.unreadMappingKey != nil })
        let unreadable = entries.filter { entry in keys[entry.id].map(entry.couldNotBeRead(withMapping:)) ?? false }
        queue.set(
            due: entries.compactMap { entry in due[entry.id].map { (entry.id, $0) } },
            unreadable: Set(unreadable.map(\.id)))
        guard task == nil, queue.isReading else { return }
        task = Task {
            while let id = queue.next() {
                let written = await writer.write(id, keepingModified: true) { entry, mappings, tracks in
                    LogbookReferences.readFigures(of: &entry, through: mappings, tracks: tracks)
                }
                if let entry = written.entry { kept(entry) }
                queue.finish(written.outcome)
            }
            task = nil
            rested()
        }
    }

    /// Returns when every session that was due has had its turn.
    public func finished() async {
        while let task { await task.value }
    }
}
