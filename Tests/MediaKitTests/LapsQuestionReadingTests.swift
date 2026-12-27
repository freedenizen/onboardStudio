import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// The question has a line for all that changes and for nothing that does not (#934): each case reads its file both
/// ways, and finds the differences without the code that asks (`LapsReadBothWays`).
@Suite("What the question about a session's laps names (#934)", .serialized)
struct LapsQuestionReadingTests {
    enum Flag: CaseIterable { case none, firstLap, firstRecordingOnly, cornersPerLap, cornersOnlyDropped, all }

    let saved = Schema21ProjectTests()
    var files: FileTimingTests { saved.files }
    var reading: LapsReadBothWays { LapsReadBothWays(files: files) }

    static func change(_ input: InputID, in project: inout Project, _ change: (inout DataInputSettings) -> Void) {
        guard let index = project.inputs.firstIndex(where: { $0.id == input }) else { return }
        project.inputs[index].changeDataSettings(change)
    }

    static func set(_ flag: Flag, on input: InputID, in project: inout Project) {
        change(input, in: &project) {
            if flag == .firstLap || flag == .all { $0.legacyFirstLap = true }
            if flag == .firstRecordingOnly || flag == .all { $0.legacyFirstRecordingOnly = true }
            if flag == .cornersPerLap || flag == .all { $0.legacyCornersPerLap = true }
            if flag == .cornersOnlyDropped || flag == .all { $0.legacyCornersOnlyDropped = true }
        }
    }

    /// Every session timed by the circuit's line and split by its gate, its turns named.
    static func retime(_ entries: [LogbookEntry], in files: FileTimingTests) throws {
        let line = try FileTimingTests.line(at: 90)
        let sectors = SectorSpec(mode: .manual, lines: [try FileTimingTests.line(at: 160)])
        try files.save(line: line, turns: try FileTimingTests.turns(), sectors: sectors)
        for var entry in entries {
            let outcome = LogbookReferences.retime(
                &entry, by: .circuit(line, sectors: sectors), through: LogbookMappings(), tracks: files.tracks)
            try #require(outcome == .read)
            try files.logbook.save(entry)
        }
    }

    // MARK: - Projects of earlier builds

    /// Both files of the project saved at schema 21: their sessions are timed as the file counts, or by the circuit.
    @Test(arguments: Flag.allCases, [false, true])
    func thoseOfTheProjectSavedAtSchema21(flag: Flag, byTheCircuit: Bool) async throws {
        defer { files.forget() }
        let entries = try saved.fillLogbook()
        if byTheCircuit { try Self.retime(entries, in: files) }
        let reached: [Set<LapsReadBothWays.Topic>] =
            byTheCircuit
            ? [[.laps, .sectors, .circuit, .turns, .reference, .best], [.laps, .sectors, .circuit, .turns]]
            : [[.laps, .sectors, .circuit, .turns], [.sectors, .circuit]]
        for index in 0...1 {
            var project = try Schema21ProjectTests.location.load()
            let id = project.dataInputs[index].id
            Self.set(flag, on: id, in: &project)
            try await reading.check(
                id, in: project, at: Schema21ProjectTests.location, reaches: reached[index], "file \(index)")
        }
    }

    @Test(arguments: Flag.allCases)
    func thoseOfTheProjectSavedAtSchema18(flag: Flag) async throws {
        defer { files.forget() }
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        var project = try Schema18ProjectTests.location.load()
        let input = try #require(project.dataInputs.first)
        let url = TrackDayImportTests.fixtures.appending(path: "racechrono-v3.csv")
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racechrono-csv", circuitID: nil,
            car: "Red")
        entry.id = try #require(input.dataSettings?.logbookEntryID)
        entry.lapTiming = .file(sectors: SectorSpec(mode: .equalDistance, count: 2))
        try files.logbook.save(entry)
        Self.set(flag, on: input.id, in: &project)
        try await reading.check(
            input.id, in: project, at: Schema18ProjectTests.location, reaches: [.sectors])
    }

    // MARK: - A file of its own

    private struct Video {
        var project: Project
        let id: InputID
        let location: ProjectLocation
    }

    /// The file of `entry` in a video, with laps of its own as `change` has them.
    private func video(of entry: LogbookEntry, _ change: (inout DataInputSettings) -> Void) -> Video {
        var settings = DataInputSettings()
        (settings.importerID, settings.logbookEntryID) = (entry.file.importerID, entry.id)
        (settings.circuitID, settings.configuration) = (entry.circuitID, entry.configuration)
        change(&settings)
        let input = Input(label: "d", source: MediaReference(path: entry.file.path), kind: .data(settings))
        return Video(
            project: Project(inputs: [input]), id: input.id,
            location: ProjectLocation(files.directory.appending(path: "x.onboardproj")))
    }

    @discardableResult
    private func check(_ video: Video, reaches reached: Set<LapsReadBothWays.Topic>) async throws -> LapsQuestion {
        try await reading.check(video.id, in: video.project, at: video.location, reaches: reached)
    }

    /// Builds before #477 listed the lap a file's lap column begins with as one that is not whole.
    @Test func theFirstLapOfAnEarlierBuild() async throws {
        defer { files.forget() }
        let entry = try await files.add(FirstLapImportTests.csv)
        let video = self.video(of: entry) { $0.legacyFirstLap = true }
        let question = try await check(video, reaches: [.laps])
        #expect(question.laps?.was.timed.isEmpty == true && question.laps?.now.timed.count == 1)
    }

    /// The fixture's drive with a kink in one straight on `laps`, as its lap column counts them, where the others go
    /// straight on. The last one is the best.
    private func kinked(on laps: ClosedRange<Int>) throws -> URL {
        let (middle, reach) = (-122.330, 0.0009)
        let lines = try String(contentsOf: FileTimingTests.counted, encoding: .utf8).split(separator: "\n").map {
            line in
            var fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 7, let latitude = Double(fields[1]), let longitude = Double(fields[2]),
                latitude > 39.5403, abs(longitude - middle) < reach, Int(fields[4]).map(laps.contains) == true
            else { return String(line) }
            let aside = 0.0002 * pow(cos((longitude - middle) / reach * .pi / 2), 2)
            fields[1] = String(format: "%.6f", latitude + aside)
            return fields.joined(separator: ",")
        }
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let url = files.directory.appending(path: "kinked.csv")
        try Data(lines.joined(separator: "\n").utf8).write(to: url)
        return url
    }

    /// Before #585 the map numbered the corners of the best lap alone, and before #598 those the other laps had and
    /// that one did not were left out.
    @Test(arguments: [Flag.cornersPerLap, .cornersOnlyDropped])
    func theCornersOfAnEarlierBuild(flag: Flag) async throws {
        defer { files.forget() }
        let entry = try await files.add(try kinked(on: flag == .cornersPerLap ? 3...3 : 0...2))
        var video = self.video(of: entry) { _ in }
        #expect(try await check(video, reaches: []).isEmpty)
        Self.set(flag, on: video.id, in: &video.project)
        let question = try await check(video, reaches: [.turns])
        #expect(question.turns?.count == (flag == .cornersPerLap ? .init(was: 3, now: 2) : .init(was: 2, now: 3)))
        #expect(question.laps == nil && question.sectors == nil)
    }

    /// An archive that was resumed, read as its first recording alone by builds before schema 21.
    @Test func whatWasRecordedAfterAPause() async throws {
        defer { files.forget() }
        let entry = try await files.add(ResumedSessionProjectTests.archive)
        let video = self.video(of: entry) { $0.legacyFirstRecordingOnly = true }
        let question = try await check(video, reaches: [.pause, .laps])
        #expect(question.readsOn && question.laps?.was.timed.count == 8 && question.laps?.now.timed.count == 28)
    }

    /// A video timed in laps of a session timed in runs, one between other lines, and one with the session's.
    @Test func runs() async throws {
        defer { files.forget() }
        let entry = try await files.add(RunImportTests.vbo)
        let lines = try #require(entry.runLines)
        let inLaps = video(of: entry) { $0.lapLine = lines.start }
        let question = try await check(inLaps, reaches: [.laps])
        #expect(question.laps?.now.areRuns == true && question.timing == nil && question.runLines == nil)

        let moved = OldVideoRunsTests.moved(lines)
        let between = video(of: entry) { ($0.lapLine, $0.runFinishLine) = (moved.start, moved.finish) }
        let other = try await check(between, reaches: [.runLines])
        #expect(other.runLines == .replaced)

        let alike = video(of: entry) { ($0.lapLine, $0.runFinishLine) = (lines.start, lines.finish) }
        #expect(try await check(alike, reaches: []).isEmpty)
    }

    /// The start and finish placed in the video, of a session its circuit's line times.
    @Test func runsThatBecomeLaps() async throws {
        defer { files.forget() }
        let (start, finish) = (try FileTimingTests.line(at: 20), try FileTimingTests.line(at: 160))
        try files.save(line: start)
        let entry = try await files.add(try files.lapless())
        let video = self.video(of: entry) { ($0.lapLine, $0.runFinishLine) = (start, finish) }
        let question = try await check(video, reaches: [.laps, .runLines])
        #expect(question.runLines == .gone && question.timing == .circuit)
    }

    @Test(arguments: [LapsQuestion.Edges.taken, .replaced, .gone, nil])
    func edges(_ wanted: LapsQuestion.Edges?) async throws {
        defer { files.forget() }
        let (mine, its) = await (CircuitRetimerTests.edges(6), CircuitRetimerTests.edges(6.01))
        try files.save(line: nil)
        let entry = try await files.add(FileTimingTests.counted)
        let key = LogbookFilter.circuitKey(of: entry)
        if wanted != .gone { try files.tracks.setEdges(wanted == nil ? mine : its, id: key) }
        let video = self.video(of: entry) { $0.trackEdges = wanted == .taken ? nil : mine }
        let question = try await check(video, reaches: wanted == nil ? [] : [.edges])
        #expect(question.edges == wanted && (question.isEmpty == (wanted == nil)))
    }

    /// The circuit's turns were set by hand: one of them is where no lap has a corner, and one has been taken away.
    @Test func cornersAtOtherPlaces() async throws {
        defer { files.forget() }
        var turns = try FileTimingTests.turns()
        try #require(turns.count > 1)
        let straight = try FileTimingTests.line(at: 5)
        turns[turns.count - 1] = TurnName(
            label: turns[turns.count - 1].label, latitude: straight.latitude, longitude: straight.longitude)
        let circuit = try #require(CircuitCatalog.identify(FormatDetector.importSession(at: FileTimingTests.counted)))
            .circuit
        try files.tracks.save(
            TrackDefinition(
                circuitID: circuit.id, name: circuit.name, latitude: circuit.latitude, longitude: circuit.longitude,
                turnNames: turns, turnsSetByHand: true))
        let entry = try await files.add(FileTimingTests.counted)
        let own = try FileTimingTests.turns()
        let video = self.video(of: entry) { $0.turnNames = own }
        let question = try await check(video, reaches: [.turns])
        #expect(question.turns?.elsewhere == 1 && question.turns?.namesGone == 0)
    }

    /// Names typed in the video, at the session's circuit, which has none of them.
    @Test func namesThatCanBeSavedFirst() async throws {
        defer { files.forget() }
        try files.save(line: nil)
        let entry = try await files.add(FileTimingTests.counted)
        let own = try FileTimingTests.turns()
        let there = video(of: entry) { $0.turnNames = own }
        let question = try await check(there, reaches: [.turns])
        #expect(question.turns?.namesGone == own.count && question.turns?.canBeSaved == true)
        let elsewhere = video(of: entry) { ($0.turnNames, $0.configuration) = (own, "Other") }
        let other = try await check(elsewhere, reaches: [.turns, .circuit])
        #expect(other.turns?.canBeSaved == false, "they would be saved for another configuration")
    }

    /// Compare Laps, Coaching and the export name laps by numbers that are other ones now, or none.
    @Test(arguments: [0, 1])
    func theLapsItNames(index: Int) async throws {
        defer { files.forget() }
        try Self.retime(try saved.fillLogbook(), in: files)
        var project = try Schema21ProjectTests.location.load()
        let (id, camera) = (project.dataInputs[index].id, project.inputs[0].id)
        // The car crossed the line on its way out, which this video counted from the second time on.
        Self.change(id, in: &project) { $0.lapLine?.ignoreFirstCrossings = 1 }
        func side(_ lap: Int) -> LapComparisonSettings.Side { .init(dataInputID: id, videoInputID: camera, lap: lap) }
        project.lapComparison = LapComparisonSettings(lap: side(1), comparedLap: side(2))
        project.coaching = CoachingSettings(dataInputID: id, lap: 1, reference: .lap(2))
        project.export.range = .laps(first: 1, last: 2)
        let question = try await reading.check(
            id, in: project, at: Schema21ProjectTests.location,
            // An export is of the first file's laps.
            reaches: index == 0 ? [.named, .export, .laps] : [.named, .laps])
        #expect(question.named.map(\.now) == (index == 0 ? [2, 3, 2, 3] : [nil, nil, nil, nil]))
    }
}
