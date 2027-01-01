import Foundation
import TelemetryKit

/// A session's kept figures read again because another attribute mapping is in force for it (#931).
///
/// The laps are the file's and no mapping moves them: their numbers and times, and so the best lap,
/// are never read again here. Everything else worked out from the samples is.
extension LogbookEntry {
    /// The mapping `session` was read with, kept as the one the figures are from.
    mutating func keepMappingKey(of session: TelemetrySession) {
        figuresMappingKey = session.mappingKey.isEmpty ? nil : session.mappingKey
        unreadMappingKey = nil
    }

    /// Whether `session` has the laps the entry lists, by number: a session timed by a circuit's line
    /// is read back without them when the line is not at hand.
    public func hasLaps(of session: TelemetrySession) -> Bool {
        laps.map(\.number) == session.laps.listed.map(\.number)
    }

    /// Whether the entry lists laps and `session`, its file read again, has none at all (#981): they were
    /// timed by a line that was not at hand. What is worked out from laps would be read as none.
    public func listsLaps(missingFrom session: TelemetrySession) -> Bool {
        !laps.isEmpty && session.laps.listed.isEmpty
    }

    /// Whether `session` times the entry's laps as the entry does: that the line it was read with may be the
    /// one they were timed by.
    public func timesLapsAlike(_ session: TelemetrySession) -> Bool {
        hasLaps(of: session)
            && zip(laps, session.laps.listed).allSatisfy { kept, read in Self.isAlike(kept.seconds, read.duration) }
    }

    /// Whether `session` splits the entry's laps as the times it keeps say, sector by sector; also when it
    /// keeps none, which nothing speaks against.
    private func splitsLapsAlike(_ session: TelemetrySession) -> Bool {
        guard sectorCount > 0 else { return true }
        return zip(laps, sectorTimes(in: session)).allSatisfy { lap, read in
            lap.sectors.count == read.count && zip(lap.sectors, read).allSatisfy { Self.isAlike($0, $1) }
        }
    }

    private static func isAlike(_ kept: Double?, _ read: Double?) -> Bool {
        switch (kept, read) {
        case (let kept?, let read?): abs(kept - read) <= SameSession.lapTolerance
        case (nil, nil): true
        default: false
        }
    }

    /// Notes that `timing` is what times its laps, when nothing was noted and `session`, its file read with
    /// that, has the laps the entry lists (#934). Nothing the driver sees changes by it. A line never crossed
    /// times nothing, though every such line gives the same one lap 0.
    ///
    /// The sectors are noted only where the times kept are those this reading gives: a session from a video came
    /// with that video's, which may be as many and cut by gates. So it is to be called after the reading's own
    /// sectors were put on the entry, where they are.
    public mutating func note(_ timing: SessionTiming, of session: TelemetrySession) {
        guard lapTiming == nil, !isRuns, !laps.isEmpty, session.crossedItsLine, timesLapsAlike(session) else { return }
        lapTiming = timing
        if !splitsLapsAlike(session) { lapTiming?.sectors = nil }
    }

    /// Of the lines that may have timed the entry's laps, in the order to try them, the first that times them
    /// as the entry does, with the reading of its file by it; `nil` when none does (#981).
    ///
    /// One that also leaves the same laps complete goes before one that does not. It is no reason to turn a
    /// line down: which lap is too short to be complete goes by the distance, which another mapping reads
    /// from another channel.
    public func timed(
        by lines: [LapLineSpec], reading: (LapLineSpec) -> TelemetrySession?
    ) -> (session: TelemetrySession, line: LapLineSpec)? {
        var alike: (session: TelemetrySession, line: LapLineSpec)?
        for line in lines {
            guard let session = reading(line), timesLapsAlike(session) else { continue }
            if laps.map(\.isComplete) == session.laps.listed.map(\.isComplete) { return (session, line) }
            alike = alike ?? (session, line)
        }
        return alike
    }

    /// Puts what `session` — this entry's file read with the mapping now in force — comes to on the
    /// entry: the top speed, the distance, the GPS and the performance runs, and with its laps their
    /// sectors and speeds, the optimal and rolling laps, the grip and the best lap's corners.
    ///
    /// Without the entry's laps in it, what belongs to them is left as it was — read from a session
    /// with none it would be lost — and is said to be behind the rest (`lapFiguresBehind`), with the
    /// circuit's `lines` the laps were looked for with.
    public mutating func readFiguresForMapping(of session: TelemetrySession, lines: LapLines = LapLines()) {
        let lapFiguresKey = lapFiguresBehind?.mappingKey ?? figuresMappingKey ?? ""
        var session = session
        session.lapMarks = lapMarks
        lapFiguresBehind = nil
        if hasLaps(of: session) {
            readFigures(of: session)
            readGrip(of: session)
            readCorners(of: session)
            // An entry still waiting for its first lap to be put right (#498) is asked about first.
            if !needsLapReading {
                let stats = SessionStats(session: session)
                optimalLap = stats.optimalLap
                optimalSources = stats.optimalSources
                fastestRollingLap = CoachingReference.fastestRolling.resolve(in: session)?.duration
            }
        } else {
            readWholeSessionFigures(of: session)
            if !laps.isEmpty, lapFiguresKey != session.mappingKey {
                lapFiguresBehind = LapFiguresBehind(mappingKey: lapFiguresKey, lines: lines)
            }
        }
        readPerformance(of: session)
        keepMappingKey(of: session)
    }

    /// The entry with the figures `read` came to, and everything else its own: for one edited while a
    /// copy of it was being read.
    public func takingFigures(from read: LogbookEntry) -> LogbookEntry {
        var entry = self
        let figures = Dictionary(read.laps.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        for index in entry.laps.indices {
            guard let lap = figures[entry.laps[index].number] else { continue }
            entry.laps[index].sectors = lap.sectors
            entry.laps[index].topSpeed = lap.topSpeed
            entry.laps[index].minSpeed = lap.minSpeed
        }
        entry.optimalLap = read.optimalLap
        entry.optimalSources = read.optimalSources
        entry.fastestRollingLap = read.fastestRollingLap
        entry.topSpeed = read.topSpeed
        entry.distanceMeters = read.distanceMeters
        entry.splitsMeasurement = read.splitsMeasurement
        entry.gps = read.gps
        entry.gpsMeasurement = read.gpsMeasurement
        entry.figuresMeasurement = read.figuresMeasurement
        entry.grip = read.grip
        entry.gripMeasurement = read.gripMeasurement
        entry.corners = read.corners
        entry.cornerMeasurement = read.cornerMeasurement
        entry.performance = read.performance
        entry.figuresMappingKey = read.figuresMappingKey
        entry.unreadMappingKey = read.unreadMappingKey
        entry.lapFiguresBehind = read.lapFiguresBehind
        // Noted by the reading, or what it was read with: another chosen meanwhile has it read again.
        entry.lapTiming = read.lapTiming
        entry.circuitLineTried = read.circuitLineTried
        return entry
    }

    /// The entry with the laps `read` came to as well (`readLaps(of:)`), and the best of them: for one
    /// edited while its laps were being read again. A run keeps the cones and the off-course it has now. Timed
    /// another way (#934), it forgets the lap it was last coached on. Between another start and finish, or between
    /// none any more, it has those too, the course they make, and its runs' cones as `read` has them (#1021).
    public func takingLaps(from read: LogbookEntry) -> LogbookEntry {
        var entry = takingFigures(from: read)
        if !hasSameLaps(as: LapsRead(read)) { entry.forgetCoachedLaps() }
        let hasOtherLines = runLines != read.runLines
        if hasOtherLines {
            (entry.runLines, entry.course, entry.coursePath) = (read.runLines, read.course, read.coursePath)
        }
        let said = hasOtherLines ? read.laps : laps
        let now = Dictionary(said.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        entry.laps = read.laps.map { lap in
            var lap = lap
            lap.cones = now[lap.number]?.cones ?? 0
            lap.offCourse = now[lap.number]?.offCourse ?? false
            return lap
        }
        entry.bestLap = read.bestLap
        entry.bestLapNumber = read.bestLapNumber
        entry.lapMeasurement = read.lapMeasurement
        entry.applyPenalties()
        return entry
    }

    /// Whether nothing read from its file has been written on it since it was `base`, nor anything that
    /// decides what is read: the laps, the ones left out, the lines they are timed by. What was read
    /// from the file for `base` may then be put on it; else it could be older than what is there. Nor, in runs, what
    /// goes over with them to other lines: the cones, the off-courses and the course (#1021).
    public func isRead(as base: LogbookEntry) -> Bool {
        func timing(_ entry: LogbookEntry) -> [[Double?]] {
            entry.laps.map {
                [Double($0.number), $0.seconds, $0.isComplete ? 1 : 0, Double($0.cones), $0.offCourse ? 1 : 0]
            }
        }
        return lapMarks == base.lapMarks && runLines == base.runLines && course == base.course
            && lapMeasurement == base.lapMeasurement
            && measuresPerformance == base.measuresPerformance && timing(self) == timing(base)
            && takingFigures(from: base) == self
    }
}

/// The sessions waiting to be read again for a change of mapping (#931), one count of them however many
/// changes are made meanwhile: what the reading shows of itself, kept apart so it can be tested.
public struct MappingReadingQueue: Sendable, Equatable {
    /// Sessions read of the sessions asked for, since the reading last came to rest.
    public private(set) var done = 0
    public private(set) var total = 0
    /// Sessions whose file was missing or could not be read, still with the figures of another mapping.
    public private(set) var unread: Set<UUID> = []
    /// The mapping each waiting session is to be read with, by its key.
    private var waiting: [UUID: String] = [:]
    private var order: [UUID] = []
    private var current: (id: UUID, key: String)?
    /// A session whose file was not there this run, and the mapping it was wanted for: looked for again
    /// at the next launch, not at each reload.
    private var missing: [UUID: String] = [:]

    public init() {}

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.done == rhs.done && lhs.total == rhs.total && lhs.unread == rhs.unread && lhs.order == rhs.order
            && lhs.current?.id == rhs.current?.id
    }

    public var isReading: Bool { current != nil || !order.isEmpty }

    /// Every session due now, in the order to read them. One waiting already keeps its place and its
    /// count; one no longer due leaves both; one read already, due once more, is counted once more.
    /// `unreadable` are the sessions whose file refused the mapping in force for them, before or now.
    public mutating func set(due: [(id: UUID, key: String)], unreadable: Set<UUID> = []) {
        let wanted = Dictionary(due.map { ($0.id, $0.key) }, uniquingKeysWith: { first, _ in first })
        missing = missing.filter { wanted[$0.key] == $0.value }
        unread = unreadable.union(missing.keys)
        for id in order where wanted[id] == nil {
            waiting[id] = nil
            total -= 1
        }
        order.removeAll { wanted[$0] == nil }
        for (id, key) in due where missing[id] != key {
            if waiting[id] == nil {
                if let current, current.id == id, current.key == key { continue }
                order.append(id)
                total += 1
            }
            waiting[id] = key
        }
        if !isReading { (done, total) = (0, 0) }
    }

    /// The next session to read, now being read; `nil`, with the counts put back, when none is left.
    public mutating func next() -> UUID? {
        guard !order.isEmpty else {
            (current, done, total) = (nil, 0, 0)
            return nil
        }
        let id = order.removeFirst()
        current = (id, waiting.removeValue(forKey: id) ?? "")
        return id
    }

    public enum Outcome: Sendable, Equatable {
        case read
        /// Its file is not where the Logbook has it.
        case missing
        /// Its file is there and could not be read.
        case unreadable
        /// It is not in the Logbook any more, or was already read.
        case nothingToDo
    }

    public mutating func finish(_ outcome: Outcome) {
        guard let current else { return }
        done += 1
        switch outcome {
        case .read, .nothingToDo: unread.remove(current.id)
        case .missing:
            unread.insert(current.id)
            missing[current.id] = current.key
        case .unreadable: unread.insert(current.id)
        }
        self.current = nil
    }
}
