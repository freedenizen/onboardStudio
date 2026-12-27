import Foundation

/// A circuit's start/finish line as its sessions share it (#934): where it is, and not how many crossings a
/// session leaves out before its first lap, which is that session's own.
extension LapLineSpec {
    /// Whether it is the same line as `other`, however many first crossings each leaves out.
    public func isSameLine(as other: LapLineSpec) -> Bool { leavingOut(other.ignoreFirstCrossings) == other }

    /// This line, with the first `crossings` of it left out.
    public func leavingOut(_ crossings: Int) -> LapLineSpec {
        var line = self
        line.ignoreFirstCrossings = max(0, crossings)
        return line
    }

    /// This line as the track library keeps it in place of `kept`: with the count that was there, as the one a
    /// session has says nothing of the circuit.
    public func forCircuit(inPlaceOf kept: LapLineSpec?) -> LapLineSpec {
        leavingOut(kept?.ignoreFirstCrossings ?? 0)
    }
}

extension LogbookEntry {
    /// The start/finish line kept for its circuit, and whose of the circuit's configurations it is: its own
    /// configuration's, or where that has none, the usual layout's (`nil`). `line` gives the one kept under a
    /// circuit's key.
    public func circuitLine(
        keptAs line: (String) -> LapLineSpec?
    ) -> (line: LapLineSpec, configuration: String?)? {
        guard let circuitID else { return nil }
        if let line = line(LogbookFilter.circuitKey(of: self)) { return (line, configuration) }
        return configuration == nil ? nil : line(circuitID).map { ($0, nil) }
    }

    /// Whether its circuit's line is the one kept under `key`: its configuration's own, or the usual layout's where
    /// that has none.
    public func goesBy(lineUnder key: String, kept line: (String) -> LapLineSpec?) -> Bool {
        let its = LogbookFilter.circuitKey(of: self)
        return its == key || (circuitID == key && line(its) == nil)
    }

    /// Whether nothing has timed it: no whole lap, and nothing noted. A line its circuit is given is then tried. Not
    /// one measured in a straight line, which has no laps to have.
    public var isUntimed: Bool {
        !isRuns && measuresPerformance != true && lapTiming == nil && completeLapCount == 0
    }

    /// Whose line a sheet opened to place a first one for it has chosen (`SessionTiming.Source.ofFirstLine`); `nil` for
    /// one that something times, which opens as it is. `line` gives the line kept under a circuit's key.
    public func placing(knowsCircuit: Bool, keptAs line: (String) -> LapLineSpec?) -> SessionTiming.Source? {
        isUntimed ? .ofFirstLine(knowsCircuit: knowsCircuit, circuitHasLine: circuitLine(keptAs: line) != nil) : nil
    }

    /// Whether a line is to be placed for it: nothing has timed it, and it has a drive to place one on.
    public var needsLine: Bool { isUntimed && !isWithoutPositions }

    /// Whether its laps are split into `sectors`. With nothing noted they are split as every earlier build did, into
    /// three equal parts.
    func isSplit(into sectors: SectorSpec) -> Bool {
        (lapTiming == nil ? SectorSpec() : lapTiming?.sectors) == sectors.cut
    }

    /// How its laps are to be split: as `definition`, its circuit's, says. While nobody has chosen that circuit's
    /// sectors, one split by the gates of its file stays so.
    public func sectorsToHave(from definition: TrackDefinition?) -> SectorSpec {
        if definition?.hasChosenSectors != true, let lapTiming, lapTiming.hasFileSectors, let gates = lapTiming.sectors
        {
            return gates
        }
        return definition?.sectors.cut ?? SectorSpec()
    }

    /// Whether it says what times it: runs have their lines, and laps what they were timed by.
    public var saysWhatTimesIt: Bool { isRuns || lapTiming != nil }

    /// Whether its laps have not been noted to be timed by anything, by an earlier build.
    public var isTimingUnknown: Bool { !isRuns && lapTiming == nil && completeLapCount > 0 }
}

/// What becomes of a circuit's sessions when its start/finish line is placed or moved, or it is given other sectors
/// (#934).
public struct CircuitRetiming: Sendable, Equatable {
    /// Timed by the circuit's line, which is another for them now.
    public var again: [UUID] = []
    /// Timed by nothing yet: the line is tried on them.
    public var untimed: [UUID] = []
    /// Split into other sectors than the circuit's new ones, and not timed again. Whatever times their laps.
    public var split: [UUID] = []
    /// Those that keep their laps, by why.
    public var keepingFileLaps = 0
    public var keepingOwnLine = 0
    /// Nothing says what timed them.
    public var unknown: [UUID] = []

    public init() {}

    private var isOfLine = true
    private var isOfSectors = false
    /// There is a session the circuit is changed from, which these are beside.
    private var isBesides = true

    /// Of `entries`, but for `session`, when the line under `key` becomes `line`, and its sectors `sectors`; `nil` for
    /// what stays as it is. Taken away (`removingLine`), the sessions it timed keep their laps, unless their configuration
    /// goes by the usual layout's then. `kept` gives the line kept under a circuit's key now. A session is reached when its
    /// circuit's line is another after it: one of a configuration with none of its own goes by the usual layout's, and
    /// no other configuration's moves it. Sectors are borrowed from no other configuration.
    public init(
        of entries: [LogbookEntry], besides session: UUID? = nil, moving key: String, to line: LapLineSpec?,
        removingLine: Bool = false, isFromCard: Bool = false, sectors: SectorSpec? = nil, kept: (String) -> LapLineSpec?
    ) {
        (isOfLine, isOfSectors, isBesides) = (line != nil || removingLine, sectors != nil, !isFromCard)
        for entry in entries where entry.id != session && !entry.isRuns {
            if isOfLine { time(entry, moving: key, to: line, kept: kept) }
            // Its laps are to be put right first, which is asked about on its own (#498).
            guard let sectors, LogbookFilter.circuitKey(of: entry) == key, entry.completeLapCount > 0,
                !entry.needsLapReading, again.last != entry.id
            else { continue }
            if !entry.isSplit(into: sectors) { split.append(entry.id) }
        }
    }

    private mutating func time(
        _ entry: LogbookEntry, moving key: String, to line: LapLineSpec?, kept: (String) -> LapLineSpec?
    ) {
        guard let after = entry.circuitLine(keptAs: { $0 == key ? line : kept($0) })?.line else { return }
        if let before = entry.circuitLine(keptAs: kept)?.line, before.isSameLine(as: after) { return }
        switch entry.lapTiming?.source {
        case .circuit:
            // One that was behind, and that the line has come back to, is timed by it already.
            if entry.lapTiming?.line?.isSameLine(as: after) != true { again.append(entry.id) }
        case .file: keepingFileLaps += 1
        case .own: keepingOwnLine += 1
        case nil:
            if entry.isUntimed { untimed.append(entry.id) }
            if entry.isTimingUnknown { unknown.append(entry.id) }
        }
    }

    /// The sessions to read, the ones that have laps first.
    public var due: [UUID] { toTime + split }
    /// Those the line is for.
    public var toTime: [UUID] { again + untimed }

    /// What Done will do to the other sessions, said before it: "Also times 4 other sessions here again and splits 2
    /// more into these sectors; 5 keep their file's laps; 1 keeps its laps, as its file is not there." `missing` are
    /// those to be timed whose file is not there, and `missingSplit` those only to be split.
    public func words(missing: Int = 0, missingSplit: Int = 0) -> String {
        func keep(_ count: Int, _ one: String, _ more: String) -> String? {
            count > 0 ? (count == 1 ? "1 keeps \(one)" : "\(count) keep \(more)") : nil
        }
        func others(_ count: Int) -> String {
            "\(count)\(isBesides ? " other" : "") session\(count == 1 ? "" : "s") here"
        }
        let (no, splits, times) =
            isBesides ? ("No other session", "Also splits", "Also times") : ("No session", "Splits", "Times")
        let timed = max(0, toTime.count - missing)
        let cut = max(0, split.count - missingSplit)
        let first =
            switch (timed, cut) {
            case (0, 0) where isOfLine && isOfSectors: "\(no) here is timed or split again"
            case (0, 0): "\(no) here is \(isOfLine ? "timed" : "split") again"
            case (0, _): "\(splits) \(others(cut)) into these sectors"
            case (_, 0): "\(times) \(others(timed))" + (untimed.isEmpty ? " again" : "")
            default:
                "\(times) \(others(timed))\(untimed.isEmpty ? " again" : "") and splits \(cut) more into these "
                    + "sectors"
            }
        let rest = [
            keep(keepingFileLaps, "its file's laps", "their file's laps"),
            keep(keepingOwnLine, "a line of its own", "lines of their own"),
            keep(missing, "its laps, as its file is not there", "their laps, as their files are not there"),
            keep(
                unknown.count, "its laps, as nothing says what timed them",
                "their laps, as nothing says what timed them"),
            keep(
                missingSplit, "its sectors, as its file is not there", "their sectors, as their files are not there"),
        ].compactMap(\.self)
        return ([first] + rest).joined(separator: "; ") + "."
    }

    /// The same, `missing` being the sessions due whose file is not there.
    public func words(missing: Set<UUID>) -> String {
        words(missing: toTime.count(where: missing.contains), missingSplit: split.count(where: missing.contains))
    }
}

/// The sessions whose kept laps or sectors are from before their circuit's line or sectors were as they are now
/// (#934). It is told from what each has noted, so nothing keeps it, and it is offered and never done unasked.
public struct TimingsBehind: Sendable, Equatable {
    /// Timed by the circuit's line as it was.
    public var line: [UUID] = []
    /// Without laps, and the circuit's line not known to have been tried on them.
    public var untimed: [UUID] = []
    /// Split into other sectors than the circuit's, or into nobody knows which. Not one in `line`, which is split
    /// as the circuit is now when it is timed again.
    public var sectors: [UUID] = []

    public var isEmpty: Bool { toTime.isEmpty && sectors.isEmpty }
    /// To be timed by the circuit's line as it is now, the ones that have laps first.
    public var toTime: [UUID] { line + untimed }

    /// `shipped` gives the line that came with the app for a circuit, which is not offered to a session with nothing
    /// noted. An earlier build's import tried the line the library had then, and noted nothing: that one, unless the
    /// driver had one of their own. Nothing on an entry says which build read it, so one that got its circuit after
    /// its file was read is taken for tried as well, though nothing was: the sheet on that session times it.
    public init(
        in entries: [LogbookEntry], definitions: [TrackDefinition], shipped: (String) -> LapLineSpec? = { _ in nil }
    ) {
        let kept = Dictionary(definitions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in entries where entry.circuitID != nil && !entry.isRuns {
            // Its laps are to be put right first, which is asked about on its own (#498).
            guard !entry.needsLapReading else { continue }
            // Tried already, and it gave the session no laps: another line may, and this one is not offered again.
            if let (now, configuration) = entry.circuitLine(keptAs: { kept[$0]?.startFinish }),
                entry.circuitLineTried?.isSameLine(as: now) != true
            {
                if entry.lapTiming?.source == .circuit, let line = entry.lapTiming?.line, !now.isSameLine(as: line) {
                    self.line.append(entry.id)
                    continue
                }
                if entry.isUntimed {
                    let isImports = entry.circuitLineTried == nil && configuration == nil
                    if !isImports || entry.circuitID.flatMap(shipped)?.isSameLine(as: now) != true {
                        untimed.append(entry.id)
                    }
                }
            }
            guard entry.completeLapCount > 0 else { continue }
            let now = entry.sectorsToHave(from: kept[LogbookFilter.circuitKey(of: entry)])
            if !entry.isSplit(into: now) { sectors.append(entry.id) }
        }
    }
    /// "3 sessions here are timed by the circuit's line as it was; 1 has no laps, and that line has not been tried on
    /// it."
    public static func words(line count: Int, untimed: Int = 0) -> String {
        let behind = "\(count) session\(count == 1 ? " here is" : "s here are") timed by the circuit's line as it was"
        guard untimed > 0 else { return behind + "." }
        let (have, them) = untimed == 1 ? ("has", "it") : ("have", "them")
        guard count > 0 else {
            return "\(untimed) session\(untimed == 1 ? "" : "s") here \(have) no laps, and the circuit's line has not "
                + "been tried on \(them)."
        }
        return "\(behind); \(untimed) \(have) no laps, and its line has not been tried on \(them)."
    }

    /// "3 sessions here are split into other sectors than their circuit has now."
    public static func words(sectors count: Int) -> String {
        "\(count) session\(count == 1 ? " here is" : "s here are") split into other sectors than "
            + "\(count == 1 ? "its" : "their") circuit has now."
    }
}

/// The session a circuit's card opens **Start/Finish and Sectors…** on (#934).
public struct CircuitTimingSession: Sendable, Equatable {
    public var entry: LogbookEntry
    /// Chosen already: the circuit's line, for a session that nothing times, as it is the circuit's card. One timed by
    /// its file or a line of its own opens as it is, or moving the circuit's line would take it off that too.
    public var choosing: SessionTiming.Source? { entry.isUntimed ? .circuit : nil }

    /// One its line times shows what moving it does, and one nothing times what placing one does; else the best
    /// session there. `nil` where there is none.
    public init?(in entries: [LogbookEntry], at key: String) {
        let here = entries.filter {
            LogbookFilter.circuitKey(of: $0) == key && !$0.isRuns && $0.measuresPerformance != true
        }
        let shown = [here.filter { $0.lapTiming?.source == .circuit }, here.filter(\.isUntimed), here]
            .first { !$0.isEmpty }
        guard let entry = shown?.min(by: { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }) else { return nil }
        self.entry = entry
    }
}

/// What a circuit's card says of its start/finish and sectors (#934).
public enum CircuitTimingLine {
    /// "Start/finish line kept; sectors: 3, of equal length." `definitions` are those of all circuits, as a
    /// configuration with no line of its own goes by the usual layout's.
    public static func make(key: String, definitions: [TrackDefinition]) -> String {
        let own = definitions.first { $0.id == key }
        let usual = definitions.first { $0.id == CircuitKey.base(of: key) }
        let line =
            own?.startFinish != nil
            ? "Start/finish line kept"
            : usual?.startFinish != nil ? "Start/finish line of the usual layout" : "No start/finish line yet"
        let sectors = (own?.sectors.cut ?? SectorSpec()).words
        return "\(line); sectors: \(sectors.prefix(1).lowercased() + sectors.dropFirst())."
    }
}
