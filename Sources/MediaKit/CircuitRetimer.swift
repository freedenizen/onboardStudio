import Foundation
import Observation
import ProjectModel
import TelemetryKit

/// A circuit's start/finish line placed or moved from one of its sessions (#934).
public struct CircuitLineMove: Sendable {
    /// `LogbookFilter.circuitKey`, of the configuration the line is kept for.
    public var key: String
    /// What the circuit is called, with its configuration.
    public var title: String
    public var line: LapLineSpec
    /// The turns pinned to their bends in the same step, where the line would have them counted another way.
    public var turns: [TurnName]?
    /// The definition to begin, for a circuit with none.
    public var fresh: TrackDefinition?

    public init(
        key: String, title: String, line: LapLineSpec, turns: [TurnName]? = nil, fresh: TrackDefinition? = nil
    ) {
        (self.key, self.title, self.line, self.turns, self.fresh) = (key, title, line, turns, fresh)
    }
}

/// Moves a circuit's start/finish line and times the sessions it reaches again (#934), and brings sessions that were
/// left behind up to it, in the background and one at a time through `LogbookFigureWriter`. Each is one step of the
/// Logbook's Undo, whole however far the reading has come.
@MainActor @Observable
public final class CircuitRetimer {
    /// Why the line was not moved; nothing is changed then.
    public enum Problem: Sendable, Equatable {
        case fileNotRead
        case noLaps
        case overtaken
        case notSaved
        case lineNotKept
    }

    @ObservationIgnored private let writer: LogbookFigureWriter
    @ObservationIgnored let logbook: () -> Logbook
    @ObservationIgnored private let mappings: () -> LogbookMappings
    @ObservationIgnored let tracks: () -> TrackLibrary
    @ObservationIgnored let wrote: (Set<UUID>) -> Void
    @ObservationIgnored let turnsChanged: ([UUID]) -> Void
    @ObservationIgnored private let rested: () -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The steps with sessions still to read; the first is the one being read.
    @ObservationIgnored var steps: [CircuitTimingStep] = []
    /// The step `activity` is of.
    @ObservationIgnored var shown: CircuitTimingStep?
    /// Sessions nothing was found to have timed, looked at once.
    @ObservationIgnored private var lookedAt: Set<UUID> = []

    /// What is going on, or what came of it until it is dismissed; `nil` with nothing to say.
    public private(set) var activity: CircuitTimingActivity?
    /// The sessions being read, or waiting to be.
    public private(set) var pending: Set<UUID> = []
    /// The one being read now.
    public private(set) var reading: Set<UUID> = []
    /// How many sessions of an earlier build are being looked at for what timed them, before a line is moved.
    public private(set) var looking = 0
    /// Those that could not be brought up to their circuit, and why, so that it is not offered over and over.
    public private(set) var left: [UUID: MappingReadingQueue.Outcome] = [:]

    /// `wrote` is told of every session written, `turnsChanged` of those whose corners have other names now without
    /// being timed again, and `rested` when nothing is left to read.
    public init(
        writer: LogbookFigureWriter, logbook: @escaping () -> Logbook, mappings: @escaping () -> LogbookMappings,
        tracks: @escaping () -> TrackLibrary, wrote: @escaping (Set<UUID>) -> Void = { _ in },
        turnsChanged: @escaping ([UUID]) -> Void = { _ in }, rested: @escaping () -> Void = {}
    ) {
        (self.writer, self.logbook, self.mappings, self.tracks) = (writer, logbook, mappings, tracks)
        (self.wrote, self.turnsChanged, self.rested) = (wrote, turnsChanged, rested)
    }

    // MARK: - Before the line is moved

    /// What moving the line under `key` to `line` does to the sessions there, but for `session`, and how many of
    /// those have no file to be read from. Those of an earlier build say nothing of what timed them: that is noted
    /// first, while the line is where it was, or their laps would not be found again after it.
    public func reach(
        moving key: String, to line: LapLineSpec, besides session: UUID
    ) async -> (retiming: CircuitRetiming, missing: Int) {
        let unknown = retiming(moving: key, to: line, besides: session).unknown.filter { !lookedAt.contains($0) }
        looking = unknown.count
        defer { looking = 0 }
        for id in unknown {
            guard !Task.isCancelled else { break }
            let written = await writer.write(id, keepingModified: true) { entry, mappings, tracks in
                LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks)
            }
            // One whose file is missing may be back by the next time.
            if written.outcome == .unreadable { lookedAt.insert(id) }
            if written.replaced != nil { wrote([id]) }
        }
        let retiming = retiming(moving: key, to: line, besides: session)
        let due = Set(retiming.due)
        let entries = logbook().entries().filter { due.contains($0.id) }
        let missing = await Task.detached(priority: .userInitiated) {
            entries.filter { $0.resolveFile(mounting: false) == nil }.count
        }.value
        return (retiming, missing)
    }

    private func retiming(moving key: String, to line: LapLineSpec, besides session: UUID) -> CircuitRetiming {
        let tracks = tracks()
        var read: [String: LapLineSpec?] = [:]
        return CircuitRetiming(of: logbook().entries(), besides: session, moving: key, to: line) { key in
            if let known = read[key] { return known }
            let line = tracks.definition(id: key)?.startFinish
            read[key] = .some(line)
            return line
        }
    }

    // MARK: - Moving it

    /// Times `session` by `timing`, whose line the circuit is given, and then every other session there that goes by
    /// the circuit's line. Says why when it could not; everything is then as it was. Returns once the line is moved,
    /// the others being read after that.
    public func move(
        _ move: CircuitLineMove, timing session: UUID, by timing: SessionTiming, name: String, undo: UndoManager?
    ) async -> Problem? {
        await stop(at: CircuitKey.base(of: move.key))
        let due = await reach(moving: move.key, to: move.line, besides: session).retiming.due
        let best = PersonalBests.best(in: logbook().entries(), circuitKey: move.key)?.seconds
        reading.insert(session)
        let turns = move.turns
        let written = await writer.write(session, keepingModified: false, withLaps: true) { entry, mappings, tracks in
            LogbookReferences.retime(&entry, by: timing, through: mappings, tracks: tracks, turns: turns)
        }
        reading.remove(session)
        if let problem = Self.problem(written) { return problem }

        let library = tracks()
        let earlier = library.definition(id: move.key)
        var activity = CircuitTimingActivity(.line, title: move.title, total: due.count + 1, done: 1)
        (activity.bestBefore, activity.circuitKey) = (best, move.key)
        let step = CircuitTimingStep(
            name: name, kept: .init(move: move, earlier: earlier), due: due, activity: activity)
        take(written, into: step)
        do {
            try keep(move, over: earlier)
        } catch {
            putBack(step.sessions)
            return .lineNotKept
        }
        if move.turns != nil { turnsChanged(besides(step)) }
        register(step, undo)
        begin(step)
        return nil
    }

    /// Brings `ids` up to their circuits' line, or sectors, as they are now, as the driver asked: one step of Undo.
    public func follow(_ work: CircuitTimingActivity.Work, of ids: [UUID], title: String, undo: UndoManager?) {
        let due = ids.filter { !pending.contains($0) }
        guard !due.isEmpty else { return }
        let step = CircuitTimingStep(
            name: work == .line ? "Time Sessions Again" : "Read Sectors Again", kept: nil, due: due,
            activity: CircuitTimingActivity(work, title: title, total: due.count))
        register(step, undo)
        begin(step)
    }

    private static func problem(_ written: LogbookFigureWriter.Written) -> Problem? {
        switch (written.notWritten, written.outcome) {
        case (.overtaken?, _): .overtaken
        case (.notSaved?, _): .notSaved
        case (nil, .missing): .fileNotRead
        case (nil, .unreadable): .noLaps
        default: nil
        }
    }

    func keep(_ move: CircuitLineMove, over earlier: TrackDefinition?) throws {
        let tracks = tracks()
        // Named since, the turns are the driver's.
        let isNamed = tracks.definition(id: move.key).map { !$0.turnNames.isEmpty } ?? false
        try tracks.setTiming(
            line: move.line.forCircuit(inPlaceOf: earlier?.startFinish), turns: isNamed ? nil : move.turns,
            id: move.key,
            fresh: { move.fresh })
        // With no definition and none to begin, nothing was written: the others would be read for a line not there.
        guard tracks.definition(id: move.key)?.startFinish?.isSameLine(as: move.line) == true else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// The sessions at the circuit that `step` does not time again, whose corners have other names all the same.
    func besides(_ step: CircuitTimingStep) -> [UUID] {
        guard let key = step.kept?.move.key else { return [] }
        let read = Set(step.due).union(step.sessions.ids)
        return logbook().entries().filter { LogbookFilter.circuitKey(of: $0) == key && !read.contains($0.id) }.map(\.id)
    }

    // MARK: - Reading the sessions

    func begin(_ step: CircuitTimingStep) {
        step.waiting = step.due.filter { !step.sessions.ids.contains($0) }
        for id in step.waiting { (left[id], step.unread[id]) = (nil, nil) }
        step.activity.done = step.activity.total - step.waiting.count
        guard !step.waiting.isEmpty else { return rested() }
        if !steps.contains(where: { $0 === step }) { steps.append(step) }
        step.activity.isReading = true
        show()
        guard task == nil else { return }
        task = Task {
            while let step = steps.first {
                while !step.waiting.isEmpty { await readNext(of: step) }
                steps.removeAll { $0 === step }
                finish(step)
            }
            task = nil
            rested()
        }
    }

    private func readNext(of step: CircuitTimingStep) async {
        let id = step.waiting.removeFirst()
        reading.insert(id)
        let isLine = step.activity.work == .line
        let written = await writer.write(id, keepingModified: false, withLaps: isLine) { entry, mappings, tracks in
            isLine
                ? LogbookReferences.followLine(of: &entry, through: mappings, tracks: tracks)
                : LogbookReferences.followSectors(of: &entry, through: mappings, tracks: tracks)
        }
        reading.remove(id)
        take(written, into: step)
        step.activity.done = step.activity.total - step.waiting.count
        step.unread[id] =
            switch (written.notWritten, written.outcome) {
            case (.some, _): .notWritten
            case (nil, .missing): .missing
            case (nil, .unreadable): .withoutLaps
            default: nil
            }
        if written.outcome == .missing || written.outcome == .unreadable { left[id] = written.outcome }
        show()
    }

    /// Notes what was written as the step's; or takes it back at once, where the step was meanwhile.
    private func take(_ written: LogbookFigureWriter.Written, into step: CircuitTimingStep) {
        guard let before = written.replaced, let now = written.entry else { return }
        var made = RetimedSessions()
        made.note(before, now)
        if step.activity.work == .line, !now.isTimed(as: .init(before)) {
            // Lap 7 is another lap now, for those coached against it too.
            for other in (try? logbook().forgetLaps(ofSession: before.id)) ?? [] {
                if let after = logbook().entry(id: other.id) { made.note(other, after) }
            }
        }
        guard !step.isTakenBack else { return putBack(made) }
        step.sessions.add(made)
        wrote(made.ids)
    }

    private func finish(_ step: CircuitTimingStep) {
        step.activity.isReading = false
        step.activity.bestsChanged = step.activity.work == .line ? step.sessions.bestsChanged : 0
        if let key = step.kept?.move.key {
            step.activity.bestNow = PersonalBests.best(in: logbook().entries(), circuitKey: key)?.seconds
        }
        shown = step.activity.hasSummary && !step.isTakenBack ? step : nil
        show()
        for waiting in step.ended { waiting.resume() }
        step.ended = []
    }

    func show() {
        pending = Set(steps.flatMap(\.waiting)).union(reading)
        let step = steps.first ?? shown
        activity = step.flatMap { $0.isTakenBack ? nil : $0.activity }
    }

    // MARK: - Stopping, and the bar

    /// **Stop**: the sessions not read yet stay as they are, and are offered to be brought up to the line.
    public func stop() {
        if let step = steps.first { stop(step) }
    }

    private func stop(_ step: CircuitTimingStep) {
        step.due.removeAll(where: step.waiting.contains)
        step.activity.total -= step.waiting.count
        step.waiting = []
        // One whose turn has not come has nothing to wait for.
        if let index = steps.firstIndex(where: { $0 === step }), index > 0 {
            steps.remove(at: index)
            finish(step)
        }
        show()
    }

    /// Stops what is being read at a circuit, and waits for the session that is half-way: its line is to be moved
    /// again, and each session belongs to the step that timed it.
    private func stop(at circuitID: String) async {
        let going = steps.filter { $0.circuitID == nil || $0.circuitID == circuitID }
        for step in going { stop(step) }
        for step in going where steps.contains(where: { $0 === step }) {
            await withCheckedContinuation { step.ended.append($0) }
        }
    }

    public func dismiss() {
        shown = nil
        show()
    }

    /// The lines or sectors kept for the circuits are others now: what could not be read by the ones before may be.
    public func definitionsChanged() { if !left.isEmpty { left = [:] } }

    /// Returns when nothing is being read.
    public func finished() async {
        while let task { await task.value }
    }
}
