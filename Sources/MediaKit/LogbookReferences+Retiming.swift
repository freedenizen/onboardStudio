import Foundation
import ProjectModel
import TelemetryKit

/// What **Start/Finish and Sectors…** is opened with (#934): a session's file as it is timed now and as it is
/// by itself, and what its circuit has to time it with.
public struct SessionTimingBasis: Sendable {
    /// The file with the laps the Logbook lists, where it can be read with them, and else as it is.
    public var session: TelemetrySession
    /// The file with its own laps: those its logger counted, or those its start gate gives. The positions, the
    /// speed and the distance are the same in both.
    public var file: TelemetrySession
    /// What times the session, noted or found; `nil` when nothing does, or no line there is gives its laps.
    public var timing: SessionTiming?
    /// Its circuit's line, and whose of the circuit's configurations it is; `nil` where none is kept.
    public var circuitLine: LapLineSpec?
    public var circuitConfiguration: String?
    /// How the circuit's laps are split; three equal parts where nothing else is kept.
    public var sectors: SectorSpec
    /// The start and the finish it is timed in runs between (#1021); `nil` for a session in laps, which is what `timing`
    /// is of.
    public var runLines: RunLines?
    /// Those its file recorded.
    public var fileRunLines: RunLines? { RunLines(file.lapGeometry) }

    public var hasFileLaps: Bool { !file.laps.isEmpty }
    public var hasPosition: Bool { (file[.latitude]?.count ?? 0) > 1 && (file[.longitude]?.count ?? 0) > 1 }

    /// The line and whose it is, for the editor.
    public var circuit: (line: LapLineSpec, configuration: String?)? {
        circuitLine.map { ($0, circuitConfiguration) }
    }
}

/// The laps and the sectors a line would give, worked out from a file already read (#934): what the sheet shows
/// while the line is moved. They are what reading the file with that line gives.
public struct TimingPreview: Sendable, Equatable {
    public var laps: TimedLaps
    /// The best lap, in the file's time.
    public var bestLap: ClosedRange<Double>?
    /// When the best lap comes to each boundary between its sectors.
    public var sectorTimes: [Double]
    /// When it comes to each of the gates, in their order; `nil` for one it does not cross, which divides nothing.
    public var gateTimes: [Double?] = []
    /// The runs, where it is of a start and a finish (#1021): `laps` is then empty, and `bestLap` is the best run.
    public var runs: TimedRuns?

    public var times: SessionTimes { runs.map { .runs($0) } ?? .laps(laps) }

    public init(laps: TimedLaps = TimedLaps(), bestLap: ClosedRange<Double>? = nil, sectorTimes: [Double] = []) {
        (self.laps, self.bestLap, self.sectorTimes) = (laps, bestLap, sectorTimes)
    }

    /// Of `file` timed by `line`, or by its own laps for `nil`; `marks` are the laps left out.
    public init(of file: TelemetrySession, line: LapLineSpec?, sectors: SectorSpec, marks: [LapMark]) {
        // Never overtaken, so it is always worked out.
        self = Self.make(of: file, line: line, sectors: sectors, marks: marks) { false } ?? TimingPreview()
    }

    /// As `init(of:line:sectors:marks:)`; `nil` once `isOvertaken` says that another line is wanted.
    static func make(
        of file: TelemetrySession, line: LapLineSpec?, sectors: SectorSpec, marks: [LapMark],
        isOvertaken: () -> Bool
    ) -> TimingPreview? {
        guard !isOvertaken() else { return nil }
        var session = file
        if let line {
            guard let timed = file.timed(by: line, isOvertaken: isOvertaken) else { return nil }
            session = timed
        }
        session.lapMarks = marks
        guard !isOvertaken() else { return nil }
        return TimingPreview(of: session, sectors: sectors)
    }

    /// Of `file` timed in runs between `lines`, the runs with the cones `entry` has for them, and those no run has any
    /// more (#1021); `nil` once `isOvertaken` says that others are wanted. No run goes across a stop of the logger, as
    /// none does once the file is read with the lines.
    static func make(
        of file: TelemetrySession, between lines: RunLines, for entry: LogbookEntry, isOvertaken: () -> Bool
    ) -> TimingPreview? {
        guard !isOvertaken() else { return nil }
        let session = file.timed(between: lines)
        guard !isOvertaken() else { return nil }
        let was = entry.runLines.map { $0 == lines ? session : file.timed(between: $0) }
        let carried = entry.runs(of: session, was: was)
        var runs = TimedRuns(of: carried.runs, perCone: entry.perCone)
        runs.lost = carried.lost
        let best = session.laps.listed.first { $0.number == runs.bestNumber }
        var preview = TimingPreview(bestLap: best.flatMap { run in run.end.map { run.start...$0 } })
        preview.runs = runs
        return preview
    }

    /// Of `session` with the laps it has.
    private init(of session: TelemetrySession, sectors: SectorSpec) {
        self.init(laps: TimedLaps(of: session))
        guard let lap = LapDeltas.sessionBest(in: session), let end = lap.end else { return }
        bestLap = lap.start...end
        // Cut as the file is when it is read, on its quickest lap, one left out too: then put on the best.
        var unmarked = session
        unmarked.lapMarks = []
        let mode = ProjectCompiler.sectorMode(sectors)
        guard let layout = Sectors.layout(mode: mode, session: unmarked),
            let distance = session[.distance], let start = distance.value(at: lap.start)
        else { return }
        func time(_ into: Double) -> Double? {
            LapComparison.time(atDistance: start + into, in: distance, between: lap.start, and: end)
        }
        sectorTimes = layout.boundaryDistances.compactMap(time)
        if case .manual(let gates) = mode {
            gateTimes = Sectors.gateDistances(of: gates, session: unmarked).map { $0.flatMap(time) }
        }
    }
}

extension TelemetrySession {
    /// This drive with the laps `line` gives: those that reading its file with that line gives.
    public func timed(by line: LapLineSpec) -> TelemetrySession { timed(by: line) { false } ?? self }

    fileprivate func timed(by line: LapLineSpec, isOvertaken: () -> Bool) -> TelemetrySession? {
        var session = self
        let laps = LapDetector.detect(
            in: self, line: ProjectCompiler.finishLine(line), ignoreFirst: line.ignoreFirstCrossings)
        guard !isOvertaken() else { return nil }
        session.laps = LapDeltas.demotingShortLaps(laps, distance: self[.distance])
        return session
    }
}

extension TelemetrySession {
    /// This drive in runs between `lines` (#1021): those that reading its file with them gives.
    public func timed(between lines: RunLines) -> TelemetrySession {
        var session = self
        let runs = RunDetector.detect(
            in: self, start: ProjectCompiler.finishLine(lines.start), finish: ProjectCompiler.finishLine(lines.finish),
            recordings: recordings)
        // One much shorter than the rest has no time, as none has once the file is read.
        session.laps = LapDeltas.demotingShortLaps(runs, distance: self[.distance])
        return session
    }
}

/// Works out one preview at a time, away from the main actor, for a line that may be dragged on before it is
/// done (#934): one whose task is cancelled stops at its next step, and those that were waiting are not begun.
public actor TimingPreviewer {
    /// How many were begun.
    private(set) var begun = 0
    /// Called as each begins: for the tests, to overtake it there.
    private let begins: @Sendable () -> Void

    public init() { self.init(begins: {}) }

    init(begins: @escaping @Sendable () -> Void) { self.begins = begins }

    /// `nil` when the task that asks is cancelled.
    public func preview(
        of file: TelemetrySession, line: LapLineSpec?, sectors: SectorSpec, marks: [LapMark]
    ) -> TimingPreview? {
        guard !Task.isCancelled else { return nil }
        begun += 1
        begins()
        return TimingPreview.make(of: file, line: line, sectors: sectors, marks: marks) { Task.isCancelled }
    }

    /// The same between a start and a finish, for the session `entry` (#1021).
    public func preview(
        of file: TelemetrySession, between lines: RunLines, for entry: LogbookEntry
    ) -> TimingPreview? {
        guard !Task.isCancelled else { return nil }
        begun += 1
        begins()
        return TimingPreview.make(of: file, between: lines, for: entry) { Task.isCancelled }
    }
}

/// A session of the Logbook timed another way (#934).
extension LogbookReferences {
    /// The start/finish line kept for the entry's circuit: its configuration's, or where that has none, the
    /// usual layout's.
    static func circuitLine(
        for entry: LogbookEntry, in tracks: TrackLibrary
    ) -> (line: LapLineSpec, configuration: String?)? {
        entry.circuitLine { tracks.definition(id: $0)?.startFinish }
    }

    /// How the laps of the entry's circuit are split now; for one split by the gates of its file, by those until the
    /// circuit's sectors are chosen.
    static func circuitSectors(for entry: LogbookEntry, in tracks: TrackLibrary) -> SectorSpec {
        entry.sectorsToHave(from: definition(for: entry, in: tracks))
    }

    /// What the sheet needs of the entry; `nil` when its file cannot be read.
    public static func timingBasis(
        of entry: LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary
    ) -> SessionTimingBasis? {
        guard let (session, timing) = loadTimed(entry, through: mappings, tracks: tracks) else { return nil }
        let isTimed =
            !entry.isRuns && !entry.laps.isEmpty && !entry.listsLaps(missingFrom: session) && !session.laps.isEmpty
        let found =
            entry.isRuns
            ? nil : entry.lapTiming ?? (isTimed && (timing.line == nil || session.crossedItsLine) ? timing : nil)
        let file =
            found?.source == .file
            ? session
            : read(entry, by: .file(sectors: circuitSectors(for: entry, in: tracks)), through: mappings, tracks)
        guard let file else { return nil }
        let circuit = circuitLine(for: entry, in: tracks)
        return SessionTimingBasis(
            session: session, file: file, timing: found, circuitLine: circuit?.line,
            circuitConfiguration: circuit?.configuration, sectors: circuitSectors(for: entry, in: tracks),
            runLines: entry.runLines)
    }

    /// The entry's file read as `timing` has it timed, with its circuit's turns, whatever the entry says now:
    /// for the file's laps, those its logger counted, else those from its start gate. `turns` are names about to be
    /// given to the circuit's, in place of those it has.
    static func read(
        _ entry: LogbookEntry, by timing: SessionTiming, through mappings: LogbookMappings, _ tracks: TrackLibrary?,
        turns: [TurnName]? = nil
    ) -> TelemetrySession? {
        guard let url = entry.resolveFile() else { return nil }
        var timed = entry
        (timed.lapTiming, timed.runLines) = (timing, nil)
        var settings = timed.readingSettings(mappings.reading(for: entry))
        if let definition = tracks.flatMap({ Self.definition(for: entry, in: $0) }) {
            settings.turnNames = definition.turnNames
            settings.turnsSetByHand = definition.turnsSetByHand
            settings.cornerLabels = definition.cornerLabels
        }
        if let turns { (settings.turnNames, settings.cornerLabels) = (turns, []) }
        guard let session = try? ProjectCompiler.importData(at: url, settings: settings) else { return nil }
        guard timing.source == .file, session.laps.isEmpty else { return session }
        return FileTiming.byGate(of: session) { gate in
            settings.lapLine = gate
            return try? ProjectCompiler.importData(at: url, settings: settings)
        }?.session ?? session
    }

    /// Times the entry by `timing`, on the entry alone: its laps and every figure of them are read from its file
    /// again. `.missing` when the file could not be read, `.unreadable` when that gives no whole lap where there
    /// are some, or the car never crossed the line: the entry is then as it was. Written by
    /// `LogbookFigureWriter`, with the laps. `turns` as for `CircuitLineMove`. One that was in runs is in laps then, and
    /// on no course (#1021).
    public static func retime(
        _ entry: inout LogbookEntry, by timing: SessionTiming, through mappings: LogbookMappings,
        tracks: TrackLibrary?, turns: [TurnName]? = nil
    ) -> MappingReadingQueue.Outcome {
        retiming(&entry, by: timing, through: mappings, tracks: tracks, turns: turns).outcome
    }

    /// `retime`, with the file as it was read for it.
    static func retiming(
        _ entry: inout LogbookEntry, by timing: SessionTiming, through mappings: LogbookMappings,
        tracks: TrackLibrary?, turns: [TurnName]? = nil
    ) -> (outcome: MappingReadingQueue.Outcome, session: TelemetrySession?) {
        guard let session = read(entry, by: timing, through: mappings, tracks, turns: turns) else {
            return (.missing, nil)
        }
        let isTimed = timing.source == .file ? !session.laps.isEmpty : session.crossedItsLine
        let keepsWholeLaps = entry.completeLapCount == 0 || session.laps.contains(where: \.isComplete)
        guard isTimed, keepsWholeLaps else { return (.unreadable, session) }
        // With no lines there is no course to look for among the other sessions.
        entry.readRuns(nil, of: session, among: [])
        entry.lapTiming = timing
        return (.read, session)
    }

    /// Times the entry in runs between `lines`, on the entry alone (#1021), whatever timed it before: its runs, every
    /// figure of them and the course they were on, which may be that of one of `entries`, the Logbook's others.
    /// `.missing` when the file could not be read, `.unreadable` when no run goes from the one to the other: the entry
    /// is then as it was. Written as `retime` is.
    public static func timeInRuns(
        _ entry: inout LogbookEntry, between lines: RunLines, through mappings: LogbookMappings, tracks: TrackLibrary?,
        among entries: [LogbookEntry]
    ) -> MappingReadingQueue.Outcome {
        var timed = entry
        (timed.runLines, timed.lapTiming) = (lines, nil)
        guard let session = loadTimed(timed, through: mappings, tracks: tracks)?.session else { return .missing }
        guard session.laps.listed.contains(where: \.isComplete) else { return .unreadable }
        entry.laps = entry.runs(of: session, was: entry.runLines.map(session.timed(between:))).runs
        entry.readRuns(lines, of: session, among: entries)
        return .read
    }

    /// Files the entry under `configuration` of its circuit, on the entry alone, and times it by that one's line
    /// if the circuit's line is what times it (#983). `.nothingToDo` where it stays timed as it is: by its file
    /// or a line of its own, or because that configuration has no line. `.missing` and `.unreadable` as
    /// `retime` has them; its laps then stay too, and what timed them is noted, so that they are found again. How many
    /// first crossings it leaves out is the session's, whichever line it is.
    public static func file(
        _ entry: inout LogbookEntry, underConfiguration configuration: String?, through mappings: LogbookMappings,
        tracks: TrackLibrary?
    ) -> MappingReadingQueue.Outcome {
        guard entry.mayBeTimedByItsCircuit else {
            entry.configuration = configuration
            return .nothingToDo
        }
        // An earlier build did not note what timed it: found by the lines of the layout it was filed under.
        var isUnread = false
        if entry.lapTiming == nil {
            if let (session, timing) = loadTimed(entry, through: mappings, tracks: tracks) {
                entry.note(timing, of: session)
            } else {
                isUnread = true
            }
        }
        entry.configuration = configuration
        guard !isUnread else { return .missing }
        guard let tracks, entry.lapTiming?.source == .circuit, let noted = entry.lapTiming?.line,
            let line = definition(for: entry, in: tracks)?.startFinish
        else { return .nothingToDo }
        let timing = SessionTiming.circuit(
            line.leavingOut(noted.ignoreFirstCrossings), configuration: configuration,
            sectors: circuitSectors(for: entry, in: tracks)
        ).keepingFileSectors(of: entry.lapTiming)
        return retime(&entry, by: timing, through: mappings, tracks: tracks)
    }

    /// Notes what timed the entry's laps, for one of an earlier build (`LogbookEntry.note(_:of:)`), on the entry
    /// alone; nothing else on it changes.
    public static func noteTiming(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary?
    ) -> MappingReadingQueue.Outcome {
        guard entry.lapTiming == nil, !entry.isRuns, !entry.laps.isEmpty else { return .nothingToDo }
        guard let (session, timing) = loadTimed(entry, through: mappings, tracks: tracks) else { return .missing }
        entry.note(timing, of: session)
        return entry.lapTiming == nil ? .unreadable : .read
    }
}
