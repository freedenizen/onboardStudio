import Foundation
import Observation
import ProjectModel
import TelemetryKit

/// A circuit's start/finish line placed or moved from one of its sessions (#934).
public struct CircuitLineMove: Sendable {
    /// The turns of the circuit, or of one of its configurations, pinned to their bends in the same step, where the
    /// line would have them counted another way.
    public struct Pinned: Sendable {
        /// `LogbookFilter.circuitKey`, of the configuration whose turns they are.
        public var key: String
        public var turns: [TurnName]
        /// The definition to begin, where there is none.
        public var fresh: TrackDefinition?

        public init(key: String, turns: [TurnName], fresh: TrackDefinition? = nil) {
            (self.key, self.turns, self.fresh) = (key, turns, fresh)
        }
    }

    /// `LogbookFilter.circuitKey`, of the configuration the line is kept for.
    public var key: String
    /// What the circuit is called, with its configuration.
    public var title: String
    public var line: LapLineSpec
    public var pinned: [Pinned]
    /// The definition to begin, for a circuit with none.
    public var fresh: TrackDefinition?

    public init(key: String, title: String, line: LapLineSpec, pinned: [Pinned] = [], fresh: TrackDefinition? = nil) {
        (self.key, self.title, self.line, self.pinned, self.fresh) = (key, title, line, pinned, fresh)
    }

    /// The definitions it writes.
    var keys: [String] { [key] + pinned.map(\.key).filter { $0 != key } }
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

    @ObservationIgnored let writer: LogbookFigureWriter
    @ObservationIgnored let logbook: () -> Logbook
    @ObservationIgnored let mappings: () -> LogbookMappings
    @ObservationIgnored let tracks: () -> TrackLibrary
    @ObservationIgnored let wrote: (Set<UUID>) -> Void
    @ObservationIgnored let turnsChanged: ([UUID]) -> Void
    @ObservationIgnored let rested: () -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The steps with sessions still to read, in their order.
    @ObservationIgnored var steps: [CircuitTimingStep] = []
    /// The step that is over and that `activity` is of, when nothing is being read.
    @ObservationIgnored var shown: CircuitTimingStep?
    /// Sessions nothing was found to have timed, looked at once.
    @ObservationIgnored var lookedAt: Set<UUID> = []
    /// Those not to be read while the line they go by is being moved.
    @ObservationIgnored private var held: Set<UUID> = []
    /// Told whenever a session has been read.
    @ObservationIgnored private var readers: [CheckedContinuation<Void, Never>] = []

    /// What is going on, or what came of it until it is dismissed; `nil` with nothing to say.
    public private(set) var activity: CircuitTimingActivity?
    /// The sessions being read, or waiting to be.
    public private(set) var pending: Set<UUID> = []
    /// The one being read now.
    public private(set) var reading: Set<UUID> = []
    /// How many sessions of an earlier build are being looked at for what timed them, before a line is moved.
    public internal(set) var looking = 0
    /// Those that could not be brought up to their circuit in this run, so that it is not offered over and over.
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

    // MARK: - Moving it

    /// Times `session` by `timing`, whose line the circuit is given, and then every other session there that goes by
    /// the circuit's line. Says why when it could not; everything is then as it was, and what was being read goes on.
    /// Returns once the line is moved, the others being read after that.
    public func move(
        _ move: CircuitLineMove, timing session: UUID, by timing: SessionTiming, name: String, undo: UndoManager?
    ) async -> Problem? {
        // Those that go by the line wait for it: each belongs to the step that timed it.
        let here = goingBy(move.key).union([session])
        await hold(here)
        defer { release(here) }
        _ = await reach(moving: move.key, to: move.line, besides: session)
        let best = PersonalBests.best(in: logbook().entries(), circuitKey: move.key)?.seconds
        reading.insert(session)
        let turns = move.pinned.first { $0.key == move.key }?.turns
        let written = await writer.write(session, keepingModified: false, withLaps: true) { entry, mappings, tracks in
            LogbookReferences.retime(&entry, by: timing, through: mappings, tracks: tracks, turns: turns)
        }
        isRead(session)
        if let problem = Self.problem(written) { return problem }

        let due = retiming(moving: move.key, to: move.line, besides: session).due
        var activity = CircuitTimingActivity(.line, title: move.title, total: due.count + 1, done: 1)
        (activity.bestBefore, activity.circuitKey) = (best, move.key)
        let step = CircuitTimingStep(
            name: name, backName: "Put Back Start/Finish", kept: .init(move, in: tracks()), due: due,
            activity: activity)
        take(written, into: step)
        do {
            try step.kept?.make(in: tracks())
        } catch {
            _ = change(step.sessions) {}
            return .lineNotKept
        }
        // Read for this step now, and not for one that was going on.
        drop(Set(due).union([session]), overtaking: move.key)
        nameTurns(of: besides(step))
        register(step, undo, name: step.name)
        begin(step)
        return nil
    }

    /// Brings `ids` up to their circuits' line, or sectors, as they are now, as the driver asked: one step of Undo.
    public func follow(_ work: CircuitTimingActivity.Work, of ids: [UUID], title: String, undo: UndoManager?) {
        let due = ids.filter { !pending.contains($0) }
        guard !due.isEmpty else { return }
        let step = CircuitTimingStep(
            name: work == .line ? "Time Sessions Again" : "Read Sectors Again",
            backName: work == .line ? "Put Back Laps" : "Put Back Sectors", kept: nil, due: due,
            activity: CircuitTimingActivity(work, title: title, total: due.count))
        register(step, undo, name: step.name)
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

    // MARK: - Reading the sessions

    func begin(_ step: CircuitTimingStep) {
        step.waiting = step.due.filter { !step.sessions.ids.contains($0) }
        for id in step.waiting { (left[id], step.unread[id]) = (nil, nil) }
        step.activity.done = step.activity.total - step.waiting.count
        guard !step.waiting.isEmpty else {
            // Nothing else to read, and still something to say of it.
            if !steps.contains(where: { $0 === step }) { finish(step) }
            return rested()
        }
        if !steps.contains(where: { $0 === step }) { steps.append(step) }
        step.activity.isReading = true
        show()
        resume()
    }

    /// The first step with a session that may be read, or with none left.
    private var next: CircuitTimingStep? {
        steps.first { step in step.waiting.isEmpty || step.waiting.contains { !held.contains($0) } }
    }

    private func resume() {
        guard task == nil, next != nil else { return }
        task = Task {
            while let step = next {
                if let id = step.waiting.first(where: { !held.contains($0) }) {
                    await read(id, for: step)
                } else {
                    steps.removeAll { $0 === step }
                    finish(step)
                }
            }
            task = nil
            rested()
        }
    }

    private func read(_ id: UUID, for step: CircuitTimingStep) async {
        step.waiting.removeAll { $0 == id }
        reading.insert(id)
        let isLine = step.activity.work == .line
        let written = await writer.write(id, keepingModified: false, withLaps: isLine) { entry, mappings, tracks in
            isLine
                ? LogbookReferences.followLine(of: &entry, through: mappings, tracks: tracks)
                : LogbookReferences.followSectors(of: &entry, through: mappings, tracks: tracks)
        }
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
        isRead(id)
        show()
    }

    private func isRead(_ id: UUID) {
        reading.remove(id)
        for reader in readers { reader.resume() }
        readers = []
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
        guard !step.isTakenBack else {
            step.late.add(made)
            return takeBackLate(step)
        }
        step.sessions.add(made)
        wrote(made.ids)
    }

    private func finish(_ step: CircuitTimingStep) {
        step.activity.isReading = false
        step.activity.bestsChanged = step.activity.work == .line ? step.sessions.bestsChanged : 0
        if let key = step.kept?.move.key {
            step.activity.bestNow = PersonalBests.best(in: logbook().entries(), circuitKey: key)?.seconds
        }
        // One a later move overtook says nothing over it, nor one that was taken back.
        if step.trouble == nil, step.isOvertaken || step.isTakenBack { return show() }
        shown = step.trouble != nil || step.activity.hasSummary ? step : nil
        show()
    }

    // MARK: - The bar

    /// What the bar is about: what is being read, else what was.
    var onShow: CircuitTimingStep? {
        (steps + [shown].compactMap(\.self)).first { !$0.isTakenBack || $0.trouble != nil }
    }

    func show() {
        pending = Set(steps.flatMap(\.waiting)).union(reading)
        activity = onShow?.activity
    }

    public func dismiss() {
        onShow?.trouble = nil
        shown = nil
        show()
    }

    /// **Stop**: the sessions not read yet stay as they are, and are offered to be brought up to the line.
    public func stop() {
        guard let step = steps.first(where: { !$0.isTakenBack }) else { return }
        step.drop(Set(step.waiting))
        show()
        resume()
    }

    /// Has the sessions `ids` wait, once the one of them that is half-way has been read.
    private func hold(_ ids: Set<UUID>) async {
        held.formUnion(ids)
        while !reading.isDisjoint(with: ids) { await withCheckedContinuation { readers.append($0) } }
    }

    private func release(_ ids: Set<UUID>) {
        held.subtract(ids)
        resume()
    }

    /// Takes `ids` out of the steps that are going on, and what was said of the line under `key` before off the bar:
    /// it is another now, and its Undo would put one back over it.
    private func drop(_ ids: Set<UUID>, overtaking key: String) {
        for step in steps {
            step.drop(ids)
            if step.kept?.move.key == key { step.isOvertaken = true }
        }
        if shown?.kept?.move.key == key { shown = nil }
    }

    /// The lines or sectors kept for the circuits are others now: what could not be read by the ones before may be,
    /// and what the bar says of a line that is there no more is over.
    public func definitionsChanged() {
        if !left.isEmpty { left = [:] }
        if let step = shown, step.trouble == nil, step.kept?.isThere(in: tracks()) == false {
            shown = nil
            show()
        }
    }

    /// Returns when nothing is being read.
    public func finished() async {
        while let task { await task.value }
    }
}
