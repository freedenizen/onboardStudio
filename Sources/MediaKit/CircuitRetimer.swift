import Foundation
import Observation
import ProjectModel
import TelemetryKit

/// A circuit's start/finish line placed or moved, its sectors changed, or both (#934).
public struct CircuitChange: Sendable {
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

    /// `LogbookFilter.circuitKey`, of the configuration it is kept for.
    public var key: String
    /// What the circuit is called, with its configuration.
    public var title: String
    /// `nil` for what stays as it is.
    public var line: LapLineSpec?
    public var sectors: SectorSpec?
    public var pinned: [Pinned]
    /// The definition to begin, for a circuit with none.
    public var fresh: TrackDefinition?

    public init(
        key: String, title: String, line: LapLineSpec? = nil, sectors: SectorSpec? = nil, pinned: [Pinned] = [],
        fresh: TrackDefinition? = nil
    ) {
        (self.key, self.title, self.line, self.sectors) = (key, title, line, sectors)
        (self.pinned, self.fresh) = (pinned, fresh)
    }

    /// The definitions it writes.
    var keys: [String] { [key] + pinned.map(\.key).filter { $0 != key } }
}

/// Changes a circuit's start/finish line and sectors and reads the sessions they reach again (#934), and brings
/// sessions that were left behind up to them, in the background and one at a time through `LogbookFigureWriter`. Each is one step of the
/// Logbook's Undo, whole however far the reading has come.
@MainActor @Observable
public final class CircuitRetimer {
    /// Why the circuit was not changed; nothing is then.
    public enum Problem: Sendable, Equatable {
        case fileNotRead
        case noLaps
        case overtaken
        case notSaved
        /// What of the circuit could not be saved: "line and sectors".
        case notKept(String)
        /// Nor could the session's laps be put back: it is timed by the line that was placed, and Undo has them.
        case lapsNotPutBack

        public static let lineNotKept = Problem.notKept("line")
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
    /// The steps that are over and have something to say, in the order they are said once nothing is being read.
    @ObservationIgnored var summaries: [CircuitTimingStep] = []
    /// Those of which something could not be written, said over everything else, the last first.
    @ObservationIgnored var troubled: [CircuitTimingStep] = []
    /// Sessions nothing was found to have timed, looked at once.
    @ObservationIgnored var lookedAt: Set<UUID> = []
    /// The lines that came with the app, by their circuit.
    @ObservationIgnored var shipped: [String: LapLineSpec?] = [:]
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

    // MARK: - Changing the circuit

    /// Times `session` by `timing`, the line of which the circuit is given where `change` has one, and then reads every
    /// other session there that goes by what changed. With no `timing` the session keeps its laps and is only split as
    /// the circuit is, before the others. Says why when it could not; everything is then as it was, and what was being
    /// read goes on. Returns once the circuit is changed, the others being read after that.
    public func make(
        _ change: CircuitChange, timing session: UUID, by timing: SessionTiming?, name: String, undo: UndoManager?
    ) async -> Problem? {
        guard let timing else { return split(change, from: session, name: name, undo: undo) }
        // Those that go by the line wait for it: each belongs to the step that timed it.
        let here = (change.line == nil ? [] : goingBy(change.key)).union([session])
        await hold(here)
        defer {
            release(here)
            show()
        }
        _ = await reach(of: change, besides: session)
        let best = PersonalBests.best(in: logbook().entries(), circuitKey: change.key)?.seconds
        reading.insert(session)
        let turns = change.pinned.first { $0.key == change.key }?.turns
        let written = await writer.write(session, keepingModified: false, withLaps: true) { entry, mappings, tracks in
            LogbookReferences.retime(&entry, by: timing, through: mappings, tracks: tracks, turns: turns)
        }
        isRead(session)
        if let problem = Self.problem(written) { return problem }

        let retiming = retiming(change, besides: session)
        let step = step(change, reading: [session] + retiming.due, isSplitting: !retiming.split.isEmpty, name: name)
        step.activity.bestBefore = best
        take(written, into: step)
        do {
            try step.kept?.make(change.parts, in: tracks())
        } catch {
            if write(step.sessions, {}) { return .notKept(change.what) }
            step.made = []
            register(step, undo, name: step.name)
            return .lapsNotPutBack
        }
        // Read for this step now, and not for one that was going on.
        drop(Set(retiming.toTime).union([session]), overtaking: change)
        nameTurns(of: besides(step))
        register(step, undo, name: step.name)
        begin(step)
        return nil
    }

    /// Changes the sectors alone. A session still to be timed by an earlier step is split by that one as they are now,
    /// and has nothing left to do here.
    private func split(_ change: CircuitChange, from session: UUID, name: String, undo: UndoManager?) -> Problem? {
        let step = step(
            change, reading: [session] + retiming(change, besides: session).due, isSplitting: true, name: name)
        do {
            try step.kept?.make(change.parts, in: tracks())
        } catch {
            return .notKept(change.what)
        }
        drop([], overtaking: change)
        register(step, undo, name: step.name)
        begin(step)
        return nil
    }

    private func step(
        _ change: CircuitChange, reading due: [UUID], isSplitting: Bool, name: String
    ) -> CircuitTimingStep {
        // What the bar calls it. One the line times is split with it, or where it gives no laps all the same.
        let work: CircuitTimingActivity.Work =
            change.line == nil ? .sectors : change.sectors == nil || !isSplitting ? .line : .both
        var activity = CircuitTimingActivity(work, title: change.title, total: due.count)
        activity.circuitKey = change.key
        let line = change.line != nil
        let step = CircuitTimingStep(
            name: name, backName: LogbookEditName.puttingBack(line: line, sectors: change.sectors != nil),
            kept: KeptCircuit(change, in: tracks()), due: due, activity: activity)
        step.isMade(change.parts)
        return step
    }

    /// Brings `ids` up to their circuits' line, or sectors, as they are now, as the driver asked: one step of Undo.
    public func follow(_ work: CircuitTimingActivity.Work, of ids: [UUID], title: String, undo: UndoManager?) {
        let due = ids.filter { !pending.contains($0) }
        guard !due.isEmpty else { return }
        withdraw { !$0.sessions.ids.isDisjoint(with: due) }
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
        step.isSaid = false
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
        let work = step.work
        // What follows from Undo is no edit: the date went back with the laps.
        let isEdit = step.activity.canUndo
        let written = await writer.write(id, keepingModified: !isEdit, withLaps: work != .sectors) {
            entry, mappings, tracks in
            switch work {
            case .line: LogbookReferences.followLine(of: &entry, through: mappings, tracks: tracks)
            case .sectors: LogbookReferences.followSectors(of: &entry, through: mappings, tracks: tracks)
            case .both: LogbookReferences.followBoth(of: &entry, through: mappings, tracks: tracks)
            }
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
        if !now.hasSameLaps(as: .init(before)) {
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
        let isTimed = step.activity.work != .sectors
        step.activity.bestsChanged = isTimed ? step.sessions.bestsChanged : 0
        step.activity.bestNow =
            !isTimed
            ? nil
            : step.kept.flatMap { kept in
                PersonalBests.best(in: logbook().entries(), circuitKey: kept.change.key)?.seconds
            }
        // One a later move overtook says nothing over it, nor one that was taken back or whose line is there no more.
        let isOver = step.isOvertaken || step.isTakenBack || !step.isTrue(in: tracks())
        if !isOver, step.activity.hasSummary {
            // In place of what was read already, and after what waits to be.
            withdraw { $0.isSaid || $0 === step }
            summaries.append(step)
        }
        show()
    }
}

// MARK: - The bar

extension CircuitRetimer {
    /// What the bar is about: what could not be written, else what is being read, else what was.
    var onShow: CircuitTimingStep? {
        troubled.last ?? steps.first { !$0.isTakenBack } ?? summaries.first
    }

    func show() {
        pending = Set(steps.flatMap(\.waiting)).union(reading)
        let step = onShow
        if let step, step === summaries.first, step.trouble == nil { step.isSaid = true }
        activity = step?.activity
    }

    /// Takes what is on show off the bar. What could not be undone or redone can still be from the Edit menu.
    public func dismiss() {
        if let step = troubled.last {
            settle(step)
        } else if let step = onShow, !step.activity.isReading {
            withdraw { $0 === step }
        }
        show()
    }

    /// Has the bar say no more of those of the steps that are over that `isOver` picks.
    func withdraw(_ isOver: (CircuitTimingStep) -> Bool) { summaries.removeAll(where: isOver) }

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
    /// it is another now, and its Undo would put one back over it. The same for the sectors; what was said of a line
    /// stays true once the sectors are others, and its Undo leaves those alone.
    private func drop(_ ids: Set<UUID>, overtaking change: CircuitChange) {
        func isOver(_ step: CircuitTimingStep) -> Bool { step.isOver(with: change) }
        for step in steps {
            step.drop(ids)
            if isOver(step) { step.isOvertaken = true }
        }
        withdraw { isOver($0) || !$0.sessions.ids.isDisjoint(with: ids) }
        // What could not be undone of the line before is no more to be tried again: that would be over this one. Laps
        // that could not be put back still can: no line goes with them.
        for step in troubled where isOver(step) {
            if step.late.isEmpty { settle(step) } else { sayLate(step) }
        }
    }

    /// The lines or sectors kept for the circuits are others now: what could not be read by the ones before may be,
    /// and what the bar says of a line that is there no more is over.
    public func definitionsChanged() {
        if !left.isEmpty { left = [:] }
        withdraw { !$0.isTrue(in: tracks()) }
        show()
    }

    /// Returns when nothing is being read.
    public func finished() async {
        while let task { await task.value }
    }
}
