import Foundation
import ProjectModel
import TelemetryKit

/// A video whose data file takes the Logbook's laps (#934), with the file read both ways: as the video has it, and as
/// its session does.
public struct LapsTaking: Sendable {
    /// What the file is to follow, and what the video was exported from last.
    public struct Request: Sendable {
        public var input: InputID
        public var setup: SessionLapSetup
        /// What the session's laps are timed by; `nil` for runs.
        public var timing: SessionTiming?
        /// The laps the export sheet remembers, which it keeps beside the project.
        public var remembered: ClosedRange<Int>?

        public init(
            _ input: InputID, setup: SessionLapSetup, timing: SessionTiming?, remembered: ClosedRange<Int>? = nil
        ) {
            (self.input, self.setup, self.timing, self.remembered) = (input, setup, timing, remembered)
        }
    }

    /// The project with it done: the laps it names are the same ones, by the numbers they have now.
    public let project: Project
    /// What it changes. Empty for a file the two read alike.
    public let question: LapsQuestion
    /// The laps the export sheet is to remember; `nil` with none of them left.
    public let remembered: ClosedRange<Int>?
    public let loaded: ProjectCompiler.LoadedProject

    /// Reads the files of `project` both ways, those `known` has already not again. `nil` for one that cannot be read,
    /// which is then left as it is.
    public static func read(
        _ request: Request, in project: Project, location: ProjectLocation,
        reusing known: ProjectCompiler.LoadedProject? = nil, globalAttributeMappings: AttributeMappingTable? = nil
    ) async throws -> LapsTaking? {
        let id = request.input
        func load(
            _ project: Project, _ known: ProjectCompiler.LoadedProject?
        ) async throws -> ProjectCompiler.LoadedProject {
            try await ProjectCompiler.load(
                project, location: location, reusing: known, globalAttributeMappings: globalAttributeMappings)
        }
        let old = try await load(project, known)
        var after = project
        after.useLogbookLaps(id, setup: request.setup)
        var new = try await load(after, old)
        guard let was = old.sessions[id], let now = new.sessions[id] else { return nil }

        after.carryLaps(of: id, by: LapCarry(from: was, to: now))
        let exported = new.exportedLaps(from: old)
        after.carryExportedLaps(by: exported)
        let remembered = request.remembered.flatMap { exported?.range(from: $0.lowerBound, to: $0.upperBound) }
        let reference = ReferenceReadBothWays(of: id, before: old, after: new)
        if let reference { after.coaching?.reference = .logbook(entryID: reference.entry.id, lap: reference.number) }
        if after != new.project { new = try await load(after, new) }

        var question = LapsQuestion(id, before: old, after: new, timing: request.timing)
        if let reference, reference.differs {
            question.reference = .init(was: reference.was?.shown, now: reference.now?.shown)
            question.referenceSession = reference.entry.nameAndTime
        }
        if let laps = request.remembered ?? project.export.range.laps {
            let now = request.remembered == nil ? after.export.range.laps : remembered
            question.exported = laps == now ? nil : .init(was: laps, now: now)
        }
        return LapsTaking(project: after, question: question, remembered: remembered, loaded: new)
    }
}

extension ExportRange {
    fileprivate var laps: ClosedRange<Int>? {
        guard case .laps(let first, let last) = self else { return nil }
        return min(first, last)...max(first, last)
    }
}

/// The lap of a session of the Logbook that Coaching reads a file against, as a file with laps of its own is read
/// against it and as a follower is (`LogbookLap`): the number it was chosen by is of the one's laps, and is another of
/// the other's.
private struct ReferenceReadBothWays {
    struct Reading {
        var lap: Lap
        var shown: LapsQuestion.OtherLap { .init(number: lap.number, seconds: lap.duration) }
    }

    let entry: LogbookEntry
    let was: Reading?
    let now: Reading?
    /// The same lap as the Logbook lists it; `nil` for its best, which one that is not there any more becomes.
    let number: Int?

    var differs: Bool { was.map { LapMoments($0.lap) } != now.map { LapMoments($0.lap) } }

    /// `nil` where Coaching reads `id` against another lap than one of the Logbook's.
    init?(of id: InputID, before: ProjectCompiler.LoadedProject, after: ProjectCompiler.LoadedProject) {
        guard let coaching = before.project.coaching, coaching.dataInputID == id,
            case .logbook(let session, let chosen) = coaching.reference,
            let one = before.project.input(id), let other = after.project.input(id)
        else { return nil }
        let logbook = Logbook(directory: ProjectCompiler.effectiveLogbookDirectory)
        guard let entry = logbook.entry(id: session) else { return nil }
        func reading(for input: Input) -> LogbookLapReading? {
            LogbookLapReading(of: entry, for: input, in: logbook, allSessions: before.globalAttributeMappings)
        }
        self.entry = entry
        let (old, new) = (reading(for: one), reading(for: other))
        let first = LogbookLap(chosen, of: entry, for: one, as: old)
        // A number of the file's laps is one of those the Logbook lists only by the moment it was driven.
        if let chosen, let carry = LogbookLap.carry(of: entry, for: one, as: old, to: other, as: new) {
            number = carry.number(of: chosen)
        } else {
            number = chosen
        }
        was = first?.lap.map(Reading.init)
        now = LogbookLap(number, of: entry, for: other, as: new)?.lap.map(Reading.init)
    }
}

/// A lap by what is driven in it, to the millisecond: a line that is the same to the last digit but one times no other.
struct LapMoments: Hashable {
    var start: Int
    var end: Int?
    var isComplete: Bool
    var kind: Lap.Kind

    init(_ lap: Lap) {
        func millisecond(_ time: Double) -> Int { Int((min(max(time, -1e9), 1e9) * 1000).rounded()) }
        (start, end) = (millisecond(lap.start), lap.end.map(millisecond))
        (isComplete, kind) = (lap.isComplete, lap.kind)
    }
}

// MARK: - What changes

extension LapsQuestion {
    /// All that `id` shows otherwise in `after`, by the two readings and not by the settings: a flag of an earlier
    /// build changes laps and corners with the same line and names.
    init(
        _ id: InputID, before: ProjectCompiler.LoadedProject, after: ProjectCompiler.LoadedProject,
        timing: SessionTiming?
    ) {
        self.init()
        guard let was = before.sessions[id], let now = after.sessions[id],
            let old = before.project.input(id)?.dataSettings, let new = after.project.input(id)?.dataSettings
        else { return }
        self.timing = new.timesRuns ? nil : timing?.source
        compareLaps(was, now)
        // Placed by hand, they are gone from the inspector and the map even where the laps come out alike.
        if let mine = RunLines(old), mine != RunLines(new) { runLines = RunLines(new) == nil ? .gone : .replaced }
        nameLaps(of: id, in: before.project, after.project, by: LapCarry(from: was, to: now))
        if let end = was.timeRange?.upperBound, let later = now.timeRange?.upperBound { readsOn = later > end + 0.001 }
        if Self.dividesOtherwise(was, now, old.sectors, new.sectors) {
            sectors = .init(was: old.sectors.cut, now: new.sectors.cut)
        }
        let circuits = Change(was: Self.circuit(old, was), now: Self.circuit(new, now))
        circuit = circuits.was == circuits.now ? nil : circuits
        compareTurns(was, now)
        turns?.canBeSaved = circuit == nil && new.circuitID != nil
        edges =
            switch (old.trackEdges, new.trackEdges) {
            case (nil, nil): nil
            case (nil, _): .taken
            case (_, nil): .gone
            case (let mine?, let kept?): mine.isSamePlaces(as: kept) ? nil : .replaced
            }
        let (pb, best) = (before.personalBests[id]?.shown, after.personalBests[id]?.shown)
        personalBest =
            before.personalBests[id]?.moments == after.personalBests[id]?.moments ? nil : .init(was: pb, now: best)
    }

    private mutating func compareLaps(_ was: TelemetrySession, _ now: TelemetrySession) {
        func numbered(_ session: TelemetrySession) -> [Int: LapMoments] {
            Dictionary(session.laps.map { ($0.number, LapMoments($0)) }) { first, _ in first }
        }
        func whole(_ session: TelemetrySession) -> [LapMoments] {
            session.laps.listed.filter(\.isComplete).map(LapMoments.init)
        }
        guard numbered(was) != numbered(now) || was.laps.count != now.laps.count else { return }
        laps = .init(
            was: Laps(TimedLaps(of: was), areRuns: was.laps.areRuns),
            now: Laps(TimedLaps(of: now), areRuns: now.laps.areRuns))
        if whole(was) != whole(now) {
            same = .otherMoments
        } else {
            let numbers = [was, now].map { $0.laps.listed.filter(\.isComplete).map(\.number) }
            same = numbers[0] == numbers[1] ? .besidesWholeOnes : .renumbered
        }
    }

    /// The laps the video names by their number, where that is another now or stands for none.
    private mutating func nameLaps(of id: InputID, in before: Project, _ after: Project, by carry: LapCarry) {
        func add(_ use: LapUse, _ number: Int, hasBest: Bool = true) {
            let now = carry.number(of: number)
            let lap = NamedLap(use: use, was: number, now: now, hasBest: hasBest)
            if now != number, !named.contains(lap) { named.append(lap) }
        }
        if let coaching = before.coaching {
            if coaching.dataInputID == id, let lap = coaching.lap { add(.coached, lap) }
            switch coaching.reference {
            case .lap(let lap) where coaching.dataInputID == id: add(.reference, lap)
            case .otherInput(id, let lap): add(.reference, lap)
            default: break
            }
        }
        guard let comparison = before.lapComparison else { return }
        for side in [comparison.lap, comparison.comparedLap] where side.dataInputID == id {
            add(.compared, side.lap, hasBest: after.lapComparison != nil)
        }
    }

    /// Whether a lap comes to the end of a sector at another moment. Laps that are not in both are other laps: where
    /// there are only those, a gate still stands where it did, and parts of a lap from another line do not.
    private static func dividesOtherwise(
        _ was: TelemetrySession, _ now: TelemetrySession, _ old: SectorSpec, _ new: SectorSpec
    ) -> Bool {
        let (one, other) = (sectorEnds(of: was), sectorEnds(of: now))
        let both = Set(one.keys).intersection(other.keys)
        if both.contains(where: { one[$0] != other[$0] }) { return true }
        guard one.count > both.count || other.count > both.count else { return false }
        return old.cut != new.cut || (both.isEmpty && old.cut.mode != .manual)
    }

    /// When each lap comes to the end of each of its sectors, in milliseconds from its start.
    static func sectorEnds(of session: TelemetrySession) -> [LapMoments: [Int?]] {
        guard let sectors = session.sectors else { return [:] }
        let laps = Dictionary(session.laps.map { ($0.number, $0) }) { first, _ in first }
        let ends = sectors.laps.compactMap { lap in
            laps[lap.lapNumber].map { (LapMoments($0), lap.times.map { $0.map { Int(($0 * 1000).rounded()) } }) }
        }
        return Dictionary(ends) { first, _ in first }
    }

    /// What the circuit the file is at is called: the one it is given, else the one it is recognised to be at.
    static func circuit(_ settings: DataInputSettings, _ session: TelemetrySession) -> String? {
        let circuit =
            settings.circuitID.map { CircuitCatalog.circuit(id: $0)?.name ?? $0 }
            ?? CircuitCatalog.identify(session)?.circuit.name
        return circuit.map { CircuitKey.title($0, configuration: settings.configuration) }
    }
}

// MARK: - The corners

extension LapsQuestion {
    /// A corner the map numbers, and what it writes there.
    struct NumberedCorner {
        var corner: Corner
        var label: String
    }

    /// Those of the lap the map draws, without the ones it leaves out (`TrackMapRenderer`).
    static func corners(of session: TelemetrySession) -> [NumberedCorner] {
        guard let reference = Sectors.referenceLap(in: session) else { return [] }
        let found = session.agreedCorners(of: reference)
        return zip(found, session.cornerNames(for: found)).filter { $1.source != .between }.map {
            NumberedCorner(corner: $0, label: $1.label)
        }
    }

    /// For each of `corners`, the one of `others` on the same bend.
    static func places(of corners: [NumberedCorner], among others: [NumberedCorner]) -> [Int?] {
        // A corner is placed by distance alone in a file without positions, which has no map.
        let bends = others.enumerated().compactMap { index, other in
            TurnName(label: "\(index)", corner: other.corner)
        }
        return CornerNaming.match(corners.map(\.corner), to: bends).map { $0.flatMap { Int(bends[$0].label) } }
    }

    private mutating func compareTurns(_ was: TelemetrySession, _ now: TelemetrySession) {
        func names(_ session: TelemetrySession) -> Set<String> {
            Set(
                session.turnNames.isEmpty ? session.cornerLabels.filter { !$0.isEmpty } : session.turnNames.map(\.label)
            )
        }
        let (old, new) = (Self.corners(of: was), Self.corners(of: now))
        let places = Self.places(of: new, among: old)
        let elsewhere = places.count { $0 == nil }
        let isRelabelled = zip(new, places).contains { corner, place in
            place.map { old[$0].label != corner.label } ?? false
        }
        let (had, has) = (names(was), names(now))
        guard had != has || isRelabelled || elsewhere > 0 || old.count != new.count else { return }
        turns = Turns(
            count: .init(was: old.count, now: new.count), namesGone: had.subtracting(has).count,
            namesTaken: has.subtracting(had).count, elsewhere: elsewhere)
    }
}

extension LapProfile {
    /// The lap as the question compares and shows it.
    var moments: [Int] { [window.start, window.end].map { Int(($0 * 1000).rounded()) } }
    fileprivate var shown: LapsQuestion.OtherLap { .init(seconds: elapsed.last) }
}
