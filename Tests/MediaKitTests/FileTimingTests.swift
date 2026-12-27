import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// What times a file added to the Logbook, and that it is noted (#934): its own laps, the start gate it
/// recorded, then its circuit's line, that of the configuration it was driven on (#983).
@Suite("What times a file added to the Logbook (#934, #983)", .serialized)
struct FileTimingTests {
    static let gated = TrackDayImportTests.fixtures.appending(path: ".circuit/start-gate.vbo")
    static let counted = ConfigurationImportTests.csv

    let directory = FileManager.default.temporaryDirectory.appending(path: "file-timing-\(UUID().uuidString)")
    var logbook: Logbook { Logbook(directory: directory.appending(path: "Logbook")) }
    var tracks: TrackLibrary { TrackLibrary(directory: directory.appending(path: "Tracks")) }

    func forget() { try? FileManager.default.removeItem(at: directory) }

    /// The fixture without the laps its logger counted.
    func lapless() throws -> URL { try LogbookMappingReadingTests.lapless(in: directory) }

    /// A line across the drive at position `index` of the fixture.
    static func line(at index: Int) throws -> LapLineSpec {
        let session = try FormatDetector.importSession(at: counted)
        return try LapLineSpec(
            latitude: #require(session[.latitude]).values[index],
            longitude: #require(session[.longitude]).values[index])
    }

    /// One near the circuit that the car never crossed.
    static func uncrossed() throws -> LapLineSpec {
        var line = try line(at: 20)
        line.latitude += 0.02
        return line
    }

    /// The turns the fixture drives, with invented names.
    static func turns() throws -> [TurnName] {
        let session = try FormatDetector.importSession(at: counted)
        let best = try #require(LapDeltas.sessionBest(in: session))
        let corners = CornerDetector.corners(of: try #require(LapProfile(lap: best, in: session)))
        return corners.enumerated().compactMap { TurnName(label: "C\($0.offset + 1)", corner: $0.element) }
    }

    func save(
        _ configuration: String? = nil, line: LapLineSpec?, turns: [TurnName] = [], sectors: SectorSpec = SectorSpec()
    ) throws {
        let circuit = try #require(CircuitCatalog.identify(FormatDetector.importSession(at: Self.counted))).circuit
        try tracks.save(
            TrackDefinition(
                circuitID: circuit.id, configuration: configuration, name: circuit.name, latitude: circuit.latitude,
                longitude: circuit.longitude, startFinish: line, sectors: sectors, turnNames: turns))
    }

    func add(_ url: URL) async throws -> LogbookEntry {
        _ = await TrackDayImport.run([url], into: logbook, tracks: tracks)
        return try #require(logbook.entries().first)
    }

    /// The laps `line` gives of the file at `url`.
    static func seconds(of url: URL, by line: LapLineSpec) throws -> [Double?] {
        try ProjectCompiler.importData(at: url, settings: DataInputSettings(lapLine: line)).laps.listed.map(\.duration)
    }

    func read(_ entry: LogbookEntry) throws -> TelemetrySession {
        try #require(LogbookReferences.load(entry, through: LogbookMappings(), tracks: tracks))
    }

    // MARK: - The file, then its circuit

    @Test func aFileThatCountsItsLapsKeepsThem() async throws {
        defer { forget() }
        try save(line: Self.line(at: 20))
        let own = try FormatDetector.importSession(at: Self.counted)
        let entry = try await add(Self.counted)
        #expect(entry.laps.map(\.seconds) == own.laps.listed.map(\.duration))
        #expect(entry.lapTiming == .file(sectors: SectorSpec()))
        #expect(try read(entry).laps == own.laps)
    }

    @Test func aFileWithNoneIsTimedByItsCircuitsLineWhichIsNoted() async throws {
        defer { forget() }
        let line = try Self.line(at: 20)
        try save(line: line)
        let url = try lapless()
        let entry = try await add(url)
        #expect(entry.completeLapCount > 1)
        #expect(try entry.laps.map(\.seconds) == Self.seconds(of: url, by: line))
        #expect(entry.lapTiming == .circuit(line, sectors: SectorSpec()) && entry.configuration == nil)
    }

    @Test func aFileNothingTimesNotesNothing() async throws {
        defer { forget() }
        let entry = try await add(try lapless())
        #expect(entry.laps.isEmpty && entry.lapTiming == nil)
    }

    /// The circuit has a line and the car never crossed it: it is not what timed the drive, neither when the
    /// file is added nor when it is read again.
    @Test func aLineNeverCrossedIsNotNoted() async throws {
        defer { forget() }
        try save(line: try Self.uncrossed())
        var entry = try await add(try lapless())
        #expect(entry.laps.map(\.number) == [0] && entry.completeLapCount == 0, "listed as before")
        #expect(entry.lapTiming == nil && entry.configuration == nil)
        #expect(try read(entry).laps.map(\.number) == [0])
        _ = LogbookReferences.readCorners(of: &entry, through: LogbookMappings(), tracks: tracks)
        #expect(entry.lapTiming == nil)
    }

    // MARK: - Its start gate

    @Test func itsStartGateTimesItBeforeTheCircuitsLine() async throws {
        defer { forget() }
        let file = try FormatDetector.importSession(at: Self.gated)
        try #require(file.laps.isEmpty && file.lapGeometry.finish == nil && file.lapGeometry.splits.count == 1)
        let gate = LapLineSpec(gate: try #require(file.lapGeometry.start))
        let line = try Self.line(at: 20)
        try save(line: line)
        let entry = try await add(Self.gated)
        #expect(entry.completeLapCount == 3)
        #expect(try entry.laps.map(\.seconds) == Self.seconds(of: Self.gated, by: gate))
        #expect(try entry.laps.map(\.seconds) != Self.seconds(of: Self.gated, by: line))
        // The sectors are the file's too, with its one split, as nobody chose the circuit's.
        #expect(entry.lapTiming?.source == .file && entry.sectorCount == 2)
        // Read back by the gate, whatever the circuit has.
        #expect(entry.timesLapsAlike(try read(entry)))
        try save(line: nil)
        #expect(entry.timesLapsAlike(try read(entry)))
        #expect(LogbookReferences.lapLines(for: entry, in: tracks) == LapLines())
    }

    @Test func itsConfigurationIsReadFromTheLapsOfItsGate() async throws {
        defer { forget() }
        try save(line: try Self.line(at: 20))
        try save("Club", line: nil, turns: try Self.turns())
        let entry = try await add(Self.gated)
        #expect(entry.configuration == "Club" && entry.lapTiming?.source == .file)
        #expect(entry.corners.allSatisfy { $0.label.hasPrefix("C") } && !entry.corners.isEmpty)
    }

    /// A gate left over from another place times nothing.
    @Test func aGateItWasNeverDrivenThroughLeavesItToTheCircuitsLine() async throws {
        defer { forget() }
        let line = try Self.line(at: 20)
        try save(line: line)
        let text = try String(contentsOf: Self.gated, encoding: .utf8)
        let start = try #require(text.components(separatedBy: "\n").first { $0.hasPrefix("Start") })
        let elsewhere = directory.appending(path: "elsewhere.vbo")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try text.replacingOccurrences(of: start, with: start.replacingOccurrences(of: "+2372", with: "+2375"))
            .write(to: elsewhere, atomically: true, encoding: .utf8)
        let entry = try await add(elsewhere)
        #expect(entry.completeLapCount > 1 && entry.lapTiming?.line == line)
    }

    @Test func aCourseWithAFinishOfItsOwnIsTimedInRunsAndNotesNoLine() async throws {
        defer { forget() }
        let entry = try await add(RunImportTests.vbo)
        #expect(entry.isRuns && entry.lapTiming == nil)
        #expect(try read(entry).laps.areRuns)
    }

    /// The video's session may be the file's first reading, before its gate was used.
    @Test func aFileAddedToAVideoIsEnteredByItsGate() throws {
        defer { forget() }
        let first = try FormatDetector.importSession(at: Self.gated)
        let entry = try ProjectLogbook.enter(.init(url: Self.gated, session: first), into: logbook).entry
        #expect(entry.completeLapCount == 3 && entry.lapTiming == .file(sectors: SectorSpec()))
        #expect(logbook.entry(id: entry.id)?.laps == entry.laps)
        #expect(logbook.entry(id: entry.id)?.lapTiming == entry.lapTiming)
        // One read already keeps the laps the video gave it, and nothing is said of what timed them.
        let line = DataInputSettings(lapLine: try Self.line(at: 20))
        let timed = try ProjectCompiler.importData(at: Self.gated, settings: line)
        let other = Logbook(directory: directory.appending(path: "Other"))
        let kept = try ProjectLogbook.enter(.init(url: Self.gated, session: timed), into: other).entry
        #expect(kept.laps.map(\.seconds) == timed.laps.listed.map(\.duration) && kept.lapTiming == nil)
    }

    // MARK: - The configuration's line (#983)

    /// The usual layout's line is somewhere else on the lap, or not on it at all.
    @Test(arguments: [true, false])
    func aFileIsTimedByTheLineOfTheConfigurationItDrove(usualIsCrossed: Bool) async throws {
        defer { forget() }
        let line = try Self.line(at: 20)
        try save("Club", line: line, turns: try Self.turns())
        try save(line: usualIsCrossed ? try Self.line(at: 60) : try Self.uncrossed())
        let url = try lapless()
        let entry = try await add(url)
        #expect(entry.configuration == "Club")
        #expect(try entry.laps.map(\.seconds) == Self.seconds(of: url, by: line))
        #expect(entry.lapTiming == .circuit(line, configuration: "Club", sectors: SectorSpec()))
    }

    @Test func aConfigurationWithNoLineIsTimedByTheOneThatWasCrossed() async throws {
        defer { forget() }
        let line = try Self.line(at: 20)
        try save("Club", line: nil, turns: try Self.turns())
        try save(line: line)
        let entry = try await add(try lapless())
        #expect(entry.configuration == "Club" && entry.completeLapCount > 1)
        #expect(entry.lapTiming == .circuit(line, sectors: SectorSpec()), "the usual layout's")
    }

    /// Its turns are the usual layout's: another configuration's line, crossed as well, has no say.
    @Test func theUsualLayoutIsTimedByItsOwn() async throws {
        defer { forget() }
        let line = try Self.line(at: 60)
        try save(line: line, turns: try Self.turns())
        try save("Club", line: try Self.line(at: 20), turns: [TurnName(label: "X", latitude: 0, longitude: 0)])
        let entry = try await add(try lapless())
        #expect(entry.configuration == nil && entry.lapTiming?.line == line)
        #expect(entry.lapTiming?.configuration == nil)
    }

    /// No turn is named, so only the lines tell: the car came round to one, and never to the usual layout's.
    @Test func withNoTurnsNamedTheOnlyLineCrossedSaysWhichItWas() async throws {
        defer { forget() }
        let (line, uncrossed) = (try Self.line(at: 20), try Self.uncrossed())
        try save("Club", line: line)
        try save(line: uncrossed)
        let url = try lapless()
        let entry = try await add(url)
        #expect(entry.configuration == "Club" && entry.lapTiming?.line == line && entry.completeLapCount > 1)
    }

    /// The usual layout's turns are named and the other's are not (#983). Turns the laps do not all drive say
    /// nothing against the only line that was crossed; laps that drive every one of them are of that layout.
    @Test func turnsNamedForTheUsualLayoutOnlyAreAskedOfTheLaps() async throws {
        defer { forget() }
        let (line, turns) = (try Self.line(at: 20), try Self.turns())
        try #require(turns.count > 1)
        try save("Club", line: line)
        let elsewhere = TurnName(label: "X", latitude: 0, longitude: 0)
        let url = try lapless()
        for named in [[elsewhere], Array(turns.dropLast()) + [elsewhere], turns + [elsewhere]] {
            try save(line: try Self.uncrossed(), turns: named)
            let entry = try await add(url)
            #expect(entry.configuration == "Club" && entry.completeLapCount > 1)
            #expect(entry.lapTiming == .circuit(line, configuration: "Club", sectors: SectorSpec()))
            try logbook.remove(id: entry.id)
        }
        try save(line: try Self.uncrossed(), turns: turns)
        let entry = try await add(url)
        #expect(entry.configuration == nil && entry.lapTiming == nil && entry.completeLapCount == 0)
    }

    /// Where the lines cannot tell, it is not guessed: the usual layout's times it if it can, as before.
    @Test func withNoTurnsNamedNothingIsGuessed() async throws {
        defer { forget() }
        let session = try FormatDetector.importSession(at: try lapless())
        let circuit = try #require(CircuitCatalog.identify(session)).circuit.id
        func timing() -> FileTiming {
            FileTiming(of: session, among: tracks.configurations(of: circuit)) {
                try? ProjectCompiler.importData(
                    at: directory.appending(path: "phone.csv"), settings: DataInputSettings(lapLine: $0))
            }
        }
        // The usual layout has no line: it may well cross this one too.
        try save("Club", line: try Self.line(at: 20))
        #expect(timing().timing == nil && timing().configuration == nil)
        // Two configurations are crossed.
        try save(line: try Self.uncrossed())
        try save("National", line: try Self.line(at: 60))
        #expect(timing().configuration == nil && !timing().session.laps.contains(where: \.isComplete))
        // And the usual layout is.
        let usual = try Self.line(at: 40)
        try save(line: usual)
        #expect(timing().configuration == nil && timing().timing?.line == usual)
        // The only one that is has turns named, and they are not the ones driven.
        try tracks.remove(id: CircuitKey.make(circuit, configuration: "National"))
        try save(line: try Self.uncrossed())
        try save("Club", line: try Self.line(at: 20), turns: [TurnName(label: "X", latitude: 0, longitude: 0)])
        #expect(timing().configuration == nil && timing().timing == nil)
    }

    // MARK: - The circuit's sectors

    enum Kind: CaseIterable { case counted, lapless, gated }

    @Test(arguments: Kind.allCases) func itsLapsAreSplitIntoTheCircuitsSectors(kind: Kind) async throws {
        defer { forget() }
        let gates = SectorSpec(mode: .manual, count: 5, lines: try [100, 200].map { try Self.line(at: $0) })
        let four = SectorSpec(count: 4)
        for (sectors, count) in [(four, 4), (gates, 3)] {
            try save(line: try Self.line(at: 20), sectors: sectors)
            let url =
                switch kind {
                case .counted: Self.counted
                case .lapless: try lapless()
                case .gated: Self.gated
                }
            let entry = try await add(url)
            #expect(entry.sectorCount == count && entry.lapTiming?.sectors == sectors.cut)
            #expect(entry.laps.contains { $0.sectors.count == count && !$0.sectors.contains(nil) })
            // Read back into the same ones, though the circuit has others by then.
            try save(line: try Self.line(at: 20), sectors: SectorSpec(count: 7))
            var again = entry
            again.readSplits(of: try read(entry))
            #expect(again.laps == entry.laps)
            try logbook.remove(id: entry.id)
        }
    }

    @Test func aConfigurationsSectorsAreItsOwn() async throws {
        defer { forget() }
        try save("Club", line: try Self.line(at: 20), turns: try Self.turns(), sectors: SectorSpec(count: 5))
        try save(line: try Self.line(at: 60), sectors: SectorSpec(count: 4))
        let entry = try await add(try lapless())
        #expect(entry.sectorCount == 5 && entry.lapTiming?.sectors?.count == 5)
        #expect(entry.corners.allSatisfy { $0.label.hasPrefix("C") } && !entry.corners.isEmpty)
    }
}
