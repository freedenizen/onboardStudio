import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// What the tests of taking a session's laps share (#934): the taking itself, and the differences between the two
/// readings, found without the code that asks about them.
struct LapsReadBothWays {
    /// What a line of the question is about. The last two are about nothing it has a line for.
    enum Topic: String, CaseIterable {
        case laps, runLines, pause, named, export, sectors, circuit, turns, edges, reference, best
        case anotherFile, somethingElse
    }

    let files: FileTimingTests

    func take(
        _ input: InputID, in project: Project, at location: ProjectLocation, remembered: ClosedRange<Int>? = nil
    ) async throws -> (before: ProjectCompiler.LoadedProject, taking: LapsTaking) {
        let id = try #require(project.input(input)?.dataSettings?.logbookEntryID)
        let entry = try #require(files.logbook.entry(id: id))
        let setup = try #require(
            SessionLapSetup(of: entry, definition: LogbookReferences.definition(for: entry, in: files.tracks)))
        return try await ProjectCompiler.$scopedLogbookDirectory.withValue(files.logbook.directory) {
            try await ProjectCompiler.$scopedTrackLibrary.withValue(files.tracks) {
                let before = try await ProjectCompiler.load(
                    project, location: location, globalAttributeMappings: AttributeMappingTable())
                let request = LapsTaking.Request(input, setup: setup, timing: entry.lapTiming, remembered: remembered)
                let taking = try await LapsTaking.read(
                    request, in: project, location: location, reusing: before,
                    globalAttributeMappings: AttributeMappingTable())
                return (before, try #require(taking))
            }
        }
    }

    /// Takes the laps, and holds the question to the differences: it has a line for each and for nothing else.
    /// `reached` are those that this case is there for, so that one whose files come to read alike fails.
    @discardableResult
    func check(
        _ input: InputID, in project: Project, at location: ProjectLocation, reaches reached: Set<Topic>,
        _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> LapsQuestion {
        let (before, taking) = try await take(input, in: project, at: location)
        let (differs, said) = (
            try Self.differences(before, taking.loaded, input), Self.topics(of: taking.question)
        )
        #expect(differs.subtracting(said).isEmpty, comment, sourceLocation: sourceLocation)
        #expect(said.subtracting(differs).isEmpty, comment, sourceLocation: sourceLocation)
        #expect(reached.subtracting(differs).isEmpty, comment, sourceLocation: sourceLocation)
        return taking.question
    }

    /// What the question has a line about.
    static func topics(of question: LapsQuestion) -> Set<Topic> {
        let lines: [(Topic, Bool)] = [
            (.laps, question.laps != nil), (.runLines, question.runLines != nil), (.pause, question.readsOn),
            (.named, !question.named.isEmpty), (.export, question.exported != nil),
            (.sectors, question.sectors != nil), (.circuit, question.circuit != nil), (.turns, question.turns != nil),
            (.edges, question.edges != nil), (.reference, question.reference != nil),
            (.best, question.personalBest != nil),
        ]
        return Set(lines.filter(\.1).map(\.0))
    }

    // MARK: - The differences

    static func differences(
        _ was: ProjectCompiler.LoadedProject, _ now: ProjectCompiler.LoadedProject, _ id: InputID
    ) throws -> Set<Topic> {
        let (old, new) = (try #require(was.sessions[id]), try #require(now.sessions[id]))
        let mine = try #require(was.project.input(id)?.dataSettings)
        let its = try #require(now.project.input(id)?.dataSettings)
        var found = ofTheProject(was, now, id)
        func note(_ topic: Topic, _ differs: Bool) { if differs { found.insert(topic) } }
        note(.laps, old.laps.map(Driven.init) != new.laps.map(Driven.init))
        note(.runLines, mine.runFinishLine != nil && RunLines(mine) != RunLines(its))
        note(.pause, (new.timeRange?.upperBound ?? 0) > (old.timeRange?.upperBound ?? 0) + 0.001)
        // A few centimetres are milliseconds of a sector's time, which an object can show.
        note(.sectors, areApart(sectorEnds(of: old), sectorEnds(of: new), by: 0.01))
        note(.turns, corners(of: old).map(\.label) != corners(of: new).map(\.label))
        // Further than a name reaches from its turn (`CornerNaming`).
        note(.turns, areApart(corners(of: old).map(\.place), corners(of: new).map(\.place), by: 40))
        note(.turns, Set(old.turnNames.map(\.label)) != Set(new.turnNames.map(\.label)))
        note(.edges, mine.trackEdges?.sanitised()?.left != its.trackEdges?.sanitised()?.left)
        note(.edges, mine.trackEdges?.sanitised()?.right != its.trackEdges?.sanitised()?.right)
        note(.circuit, circuit(mine, old) != circuit(its, new))
        // The settings that are none of the laps', the sectors' or the circuit's.
        var rest = its
        rest.setLaps(as: mine)
        note(.somethingElse, rest != mine)
        note(.anotherFile, was.sessions.contains { $0.key != id && $0.value.laps != now.sessions[$0.key]?.laps })
        return found
    }

    /// Those of what the video draws and exports.
    private static func ofTheProject(
        _ was: ProjectCompiler.LoadedProject, _ now: ProjectCompiler.LoadedProject, _ id: InputID
    ) -> Set<Topic> {
        var found: Set<Topic> = []
        func note(_ topic: Topic, _ differs: Bool) { if differs { found.insert(topic) } }
        func bests(_ loaded: ProjectCompiler.LoadedProject) -> [InputID: [Int]] {
            loaded.personalBests.mapValues { [$0.window.start, $0.window.end].map { Int(($0 * 1000).rounded()) } }
        }
        note(.best, bests(was) != bests(now))
        let (coached, coaching) = (was.project.coaching, now.project.coaching)
        note(.named, coached?.lap != coaching?.lap)
        if case .logbook = coached?.reference, coached?.dataInputID == id {
            let windows = [was, now].map { $0.coaching[id]?.reference.window }
            note(.reference, windows[0]?.start != windows[1]?.start || windows[0]?.end != windows[1]?.end)
        } else {
            note(.named, coached?.reference != coaching?.reference)
        }
        note(.named, was.project.lapComparison != now.project.lapComparison)
        note(.export, was.project.export != now.project.export)
        note(.somethingElse, was.project.displayObjects != now.project.displayObjects)
        return found
    }

    /// A lap by its number and by what is driven in it.
    private struct Driven: Equatable {
        var number: Int
        var milliseconds: [Int]
        var isWhole: Bool

        init(_ lap: Lap) {
            (number, isWhole) = (lap.number, lap.isComplete)
            milliseconds = [lap.start, lap.end ?? -1].map { Int(($0 * 1000).rounded()) }
        }
    }

    private typealias Place = (latitude: Double, longitude: Double)

    /// Where on the track each sector but the last ends.
    private static func sectorEnds(of session: TelemetrySession) -> [Place] {
        guard let layout = session.sectors?.layout, let lap = Sectors.referenceLap(in: session) else { return [] }
        return layout.boundaryDistances.compactMap {
            LapComparison.point(atDistanceInto: lap, metres: $0, session: session).map { ($0.latitude, $0.longitude) }
        }
    }

    private static func corners(of session: TelemetrySession) -> [(label: String, place: Place)] {
        guard let lap = Sectors.referenceLap(in: session) else { return [] }
        let found = session.agreedCorners(of: lap)
        return zip(found, session.cornerNames(for: found)).filter { $1.source != .between }.map {
            ($1.label, ($0.apexLatitude ?? 0, $0.apexLongitude ?? 0))
        }
    }

    private static func circuit(_ settings: DataInputSettings, _ session: TelemetrySession) -> [String?] {
        [settings.circuitID ?? CircuitCatalog.identify(session)?.circuit.id, settings.configuration]
    }

    private static func areApart(_ some: [Place], _ others: [Place], by metres: Double) -> Bool {
        some.count != others.count
            || zip(some, others).contains {
                DerivedChannels.distance(
                    lat1: $0.latitude, lon1: $0.longitude, lat2: $1.latitude, lon2: $1.longitude) > metres
            }
    }
}

extension DataInputSettings {
    /// With all that the offer changes as `other` has it.
    fileprivate mutating func setLaps(as other: DataInputSettings) {
        followsLogbookLaps = other.followsLogbookLaps
        (lapLine, runFinishLine, sectors) = (other.lapLine, other.runFinishLine, other.sectors)
        (circuitID, configuration) = (other.circuitID, other.configuration)
        (cornerLabels, turnNames, turnsSetByHand) = (other.cornerLabels, other.turnNames, other.turnsSetByHand)
        trackEdges = other.trackEdges
        (legacyFirstLap, legacyFirstRecordingOnly) = (other.legacyFirstLap, other.legacyFirstRecordingOnly)
        legacyLapsAcrossStops = other.legacyLapsAcrossStops
        (legacyCornersPerLap, legacyCornersOnlyDropped) = (other.legacyCornersPerLap, other.legacyCornersOnlyDropped)
    }
}
