import Foundation
import ProjectModel
import TelemetryKit

// MARK: - Before the line is moved

extension CircuitRetimer {
    /// What `change` does to the sessions there, but for `session`, and which of those have no file to be read from.
    /// Those of an earlier build say nothing of what timed them: that is noted before a line is moved, while it is where
    /// it was, or their laps would not be found again after it.
    public func reach(
        of change: CircuitChange, besides session: UUID?
    ) async -> (retiming: CircuitRetiming, missing: Set<UUID>) {
        let unknown = retiming(change, besides: session).unknown.filter { !lookedAt.contains($0) }
        // One that is overtaken may still be looking while the next begins.
        looking += unknown.count
        defer { looking -= unknown.count }
        for id in unknown {
            guard !Task.isCancelled else { break }
            let written = await writer.write(id, keepingModified: true) { entry, mappings, tracks in
                LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks)
            }
            // One whose file is missing may be back by the next time.
            if written.outcome == .unreadable { lookedAt.insert(id) }
            if written.replaced != nil { wrote([id]) }
        }
        let retiming = retiming(change, besides: session)
        let due = Set(retiming.due)
        let entries = logbook().entries().filter { due.contains($0.id) }
        let missing = await Task.detached(priority: .userInitiated) {
            Set(entries.filter { $0.resolveFile(mounting: false) == nil }.map(\.id))
        }.value
        return (retiming, missing)
    }

    func retiming(_ change: CircuitChange, besides session: UUID?) -> CircuitRetiming {
        CircuitRetiming(
            of: logbook().entries(), besides: session, moving: change.key, to: change.line,
            removingLine: change.removesLine, isFromCard: session == nil, sectors: change.sectors, kept: keptLines())
    }

    /// The sessions whose circuit's line is the one under `key`.
    func goingBy(_ key: String) -> Set<UUID> {
        let kept = keptLines()
        return Set(logbook().entries().filter { $0.goesBy(lineUnder: key, kept: kept) }.map(\.id))
    }

    /// The line kept under a circuit's key, each read once.
    private func keptLines() -> (String) -> LapLineSpec? {
        let tracks = tracks()
        var read: [String: LapLineSpec?] = [:]
        return { key in
            if let known = read[key] { return known }
            let line = tracks.definition(id: key)?.startFinish
            read[key] = .some(line)
            return line
        }
    }

    /// The turns of the circuit's configurations that go by the usual layout's line, kept on their bends as those of
    /// the layout are (`TurnPins`), where that line is moved to `line`: their own sessions say which bend is which
    /// number there. Nothing for a configuration none of whose sessions can be read. With no session in hand the turns
    /// under `key` are kept too, from its own (`includingItsOwn`).
    public func pins(
        moving key: String, to line: LapLineSpec, goals: [Goal], includingItsOwn: Bool = false,
        plan: (String) -> NextSessionPlan?
    ) async -> [String: TurnPins] {
        let isUsual = CircuitKey.base(of: key) == key
        guard isUsual || includingItsOwn else { return [:] }
        let kept = keptLines()
        let borrowing = logbook().entries().filter { entry in
            guard entry.completeLapCount > 0 else { return false }
            if LogbookFilter.circuitKey(of: entry) == key { return includingItsOwn }
            return isUsual && entry.configuration != nil && entry.goesBy(lineUnder: key, kept: kept)
        }
        var result: [String: TurnPins] = [:]
        for (its, entries) in Dictionary(grouping: borrowing, by: LogbookFilter.circuitKey(of:)) {
            guard
                let turns = TurnPins.Kept(
                    definition: tracks().definition(id: its), key: its, goals: goals, plan: plan(its))
            else { continue }
            // The line is where it numbers them from; the best lap is the one they are counted on.
            let ordered = entries.sorted { one, other in
                let (first, second) = (one.lapTiming?.source == .circuit, other.lapTiming?.source == .circuit)
                return first == second ? (one.bestLap ?? .infinity) < (other.bestLap ?? .infinity) : first
            }
            let (mappings, tracks) = (mappings(), tracks())
            result[its] =
                await Task.detached(priority: .userInitiated) {
                    for entry in ordered.prefix(3) where !Task.isCancelled {
                        guard
                            let session = LogbookReferences.loadTimed(entry, through: mappings, tracks: tracks)?.session
                        else { continue }
                        return TurnPins(turns, before: session, after: session.timed(by: line))
                    }
                    return nil
                }.value
        }
        return result
    }

    /// Those of `entries` that are behind their circuits, and are to be offered to be brought up to them: not those
    /// being read, nor those this run could not read.
    public func behind(in entries: [LogbookEntry], definitions: [TrackDefinition]) -> TimingsBehind {
        TimingsBehind(
            in: entries.filter { !pending.contains($0.id) && left[$0.id] == nil }, definitions: definitions,
            shipped: shippedLine)
    }

    /// The line that came with the app for the circuit `id`, read once: it is asked for whenever the list is drawn.
    private func shippedLine(_ id: String) -> LapLineSpec? {
        if let known = shipped[id] { return known }
        let line = tracks().builtInDefinition(id: id)?.startFinish
        shipped[id] = .some(line)
        return line
    }
}
