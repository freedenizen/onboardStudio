import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// A file that recorded sector gates, at a circuit nobody has chosen the sectors of (#934): the Logbook and the video
/// both split its laps by them until somebody does, and a session that was there before keeps what it shows.
extension FileTimingTests {
    func gates() throws -> SectorSpec {
        try #require(try FormatDetector.importSession(at: Self.gated).recordedSectors)
    }

    var key: String {
        get throws { try #require(logbook.entries().first.map(LogbookFilter.circuitKey(of:))) }
    }

    @Test func aFileWithSectorGatesIsSplitByThemUntilTheCircuitsAreChosen() async throws {
        defer { forget() }
        try save(line: try Self.line(at: 20))
        let entry = try await add(Self.gated)
        let gates = try gates()
        #expect(entry.lapTiming == SessionTiming.file().split(byFileGates: gates) && entry.sectorCount == gates.count)
        #expect(entry.laps.filter(\.isComplete).allSatisfy { $0.sectors.count == gates.count })
        // Read again in each way there is, it keeps them.
        let back = try read(entry)
        #expect(entry.timesLapsAlike(back) && back.sectors?.count == gates.count)
        var again = entry
        let kept = LogbookReferences.circuitSectors(for: entry, in: tracks)
        let line = SessionTiming.own(try Self.line(at: 20), sectors: kept)
        #expect(LogbookReferences.retime(&again, by: line, through: LogbookMappings(), tracks: tracks) == .read)
        #expect(again.sectorCount == gates.count)
    }

    @Test func theCircuitsChosenSectorsAreTheFilesToo() async throws {
        defer { forget() }
        let quarters = SectorSpec(mode: .equalDistance, count: 4)
        try save(line: nil, sectors: quarters)
        #expect(try await add(Self.gated).lapTiming == .file(sectors: quarters))
        // Three equal parts that were chosen are the circuit's as any other are.
        let other = FileTimingTests()
        defer { other.forget() }
        try other.save(line: nil)
        let id = try #require(other.tracks.all().first?.id)
        try other.tracks.setTiming(line: nil, sectors: SectorSpec(), id: id)
        #expect(try await other.add(Self.gated).lapTiming == .file(sectors: SectorSpec()))
    }

    /// One an earlier build added has three equal parts, noted or not, and reading its file again changes nothing.
    @Test(arguments: [true, false])
    func aSessionThatWasThereKeepsTheSectorsItShows(isNoted: Bool) async throws {
        defer { forget() }
        try save(line: nil)
        var entry = try await add(Self.gated)
        let first = try FormatDetector.importSession(at: Self.gated)
        let gate = LapLineSpec(gate: try #require(first.lapGeometry.start))
        entry.readLaps(of: try ProjectCompiler.importData(at: Self.gated, settings: DataInputSettings(lapLine: gate)))
        entry.lapTiming = isNoted ? .file(sectors: SectorSpec()) : nil
        try logbook.save(entry)
        #expect(entry.sectorCount == 3)
        #expect((try read(entry)).sectors?.count == 3)
        #expect(TimingsBehind(in: [entry], definitions: tracks.all()).sectors.isEmpty)
        var again = entry
        _ = LogbookReferences.readCorners(of: &again, through: LogbookMappings(), tracks: tracks)
        #expect(again.sectorCount == 3 && again.lapTiming?.hasFileSectors != true)
    }

    // MARK: - Added to a video

    /// What the Logbook makes of a file handed to it, and of the same one added to a video, is the same.
    @Test(arguments: Kind.allCases)
    func aFileAddedToAVideoIsEnteredAsOneAddedToTheLogbook(kind: Kind) async throws {
        defer { forget() }
        try save(line: try Self.line(at: 20))
        try save("Club", line: try Self.line(at: 20), turns: try Self.turns())
        let url =
            switch kind {
            case .counted: Self.counted
            case .lapless: try lapless()
            case .gated: Self.gated
            }
        let imported = try await add(url)
        let session = try FormatDetector.importSession(at: url)
        var request = ProjectLogbook.Request(url: url, session: session, circuitID: imported.circuitID)
        request.timed = TimedFile(
            of: session, at: url, settings: DataInputSettings(), mappings: AttributeMappingResolver(), tracks: tracks)
        let video = Logbook(directory: directory.appending(path: "Video"))
        let entered = try ProjectLogbook.enter(request, into: video).entry
        #expect(entered.lapTiming == imported.lapTiming && entered.configuration == imported.configuration)
        #expect(entered.laps == imported.laps && entered.bestLapNumber == imported.bestLapNumber)
        #expect(entered.completeLapCount > 1)
        // And so the video has something to follow.
        #expect(SessionLapSetup(of: entered, definitions: tracks.definitionIfReadable) != nil)
    }

    @Test func aFileNothingTimesIsEnteredWithoutLapsAndACourseInRuns() throws {
        defer { forget() }
        let url = try lapless()
        let session = try FormatDetector.importSession(at: url)
        var request = ProjectLogbook.Request(url: url, session: session)
        request.timed = TimedFile(
            of: session, at: url, settings: DataInputSettings(), mappings: AttributeMappingResolver(), tracks: tracks)
        #expect(request.timed != nil)
        let entry = try ProjectLogbook.enter(request, into: logbook).entry
        #expect(entry.laps.isEmpty && entry.lapTiming == nil)
        let course = try FormatDetector.importSession(at: RunImportTests.vbo)
        #expect(
            TimedFile(
                of: course, at: RunImportTests.vbo, settings: DataInputSettings(),
                mappings: AttributeMappingResolver(), tracks: tracks) == nil)
    }

    // MARK: - Runs set in the video

    @Test func runsPlacedInAVideoAreTheSessionsAndLapsAgainSayWhatTimesThem() async throws {
        defer { forget() }
        let line = try Self.line(at: 20)
        try save(line: line)
        var entry = try await add(try lapless())
        let url = try #require(entry.resolveFile())
        func keep(_ settings: DataInputSettings) throws {
            let session = try ProjectCompiler.importData(at: url, settings: settings)
            ProjectLogbook.keep(runsOf: settings, read: session, on: &entry, in: logbook, tracks: tracks)
        }
        var settings = DataInputSettings(lapLine: line)
        settings.runFinishLine = try Self.line(at: 60)
        try keep(settings)
        #expect(entry.isRuns && entry.runLines == RunLines(settings) && entry.lapTiming == nil)
        settings.runFinishLine = nil
        try keep(settings)
        #expect(!entry.isRuns && entry.lapTiming == .circuit(line, sectors: SectorSpec()))
        settings.runFinishLine = try Self.line(at: 60)
        try keep(settings)
        settings.lapLine = try Self.line(at: 40)
        settings.runFinishLine = nil
        try keep(settings)
        #expect(entry.lapTiming == .own(try Self.line(at: 40), sectors: SectorSpec()))
        // One it never crossed times nothing.
        settings.lapLine = try Self.uncrossed()
        try keep(settings)
        #expect(entry.lapTiming == nil)
    }
}
