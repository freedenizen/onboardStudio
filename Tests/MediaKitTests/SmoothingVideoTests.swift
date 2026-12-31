import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #935: a video that resamples or smooths its data times its own laps on what came of that. Whatever it writes to the
/// Logbook, as a file is entered from it or its runs are placed, has the times as recorded: what the same video would
/// have written without the smoothing.
@Suite("A video's smoothing moves no time in the Logbook (#935)", .serialized)
struct SmoothingVideoTests {
    let files = FileTimingTests()
    let drives = LogbookMappingReadingTests()

    func forget() {
        files.forget()
        try? FileManager.default.removeItem(at: drives.directory)
    }

    /// A file and what the video says of it.
    enum Kind: CaseIterable {
        /// Its logger counted the laps.
        case counted
        /// The same, timed by a line of the video's own that nothing in the Logbook knows of.
        case countedByAnotherLine
        case countedTrimmed
        /// No laps of its own, and a narrow line of the video's in a slow corner; that and a trim.
        case ownLine, ownLineTrimmed
        /// By the start gate it recorded.
        case gated
        /// By its circuit's line.
        case circuitLine
        /// A course with a start and a finish.
        case runs
    }

    func file(_ kind: Kind) throws -> (url: URL, settings: DataInputSettings) {
        var settings = DataInputSettings()
        let trim = TrimRange(start: 30, end: 230)
        switch kind {
        case .counted: return (FileTimingTests.counted, settings)
        case .countedByAnotherLine:
            settings.lapLine = try FileTimingTests.line(at: 60)
            return (FileTimingTests.counted, settings)
        case .countedTrimmed:
            let laps = try FormatDetector.importSession(at: FileTimingTests.counted).laps
            settings.trim = TrimRange(start: try #require(laps.dropFirst().first).start - 1, end: nil)
            return (FileTimingTests.counted, settings)
        case .ownLine, .ownLineTrimmed:
            settings.lapLine = LogbookMappingReadingTests.hairpinLine
            if kind == .ownLineTrimmed { settings.trim = trim }
            return (try drives.hairpins(), settings)
        case .gated: return (FileTimingTests.gated, settings)
        case .circuitLine:
            try files.save(line: try FileTimingTests.line(at: 20))
            return (try files.lapless(), settings)
        case .runs: return (RunImportTests.vbo, try RunImportTests.settings(runs: true))
        }
    }

    /// The video as the editor has it once it is read.
    func video(_ url: URL, _ settings: DataInputSettings) throws -> (
        loaded: ProjectCompiler.LoadedProject, input: Input
    ) {
        let input = Input(label: "d", source: MediaReference(path: url.path), kind: .data(settings))
        let session = try ProjectCompiler.importData(at: url, settings: settings)
        let location = ProjectLocation(files.directory.appending(path: "x.onboardproj"))
        return (
            .init(
                project: Project(inputs: [input]), location: location, sessions: [input.id: session], mediaInfo: [:]),
            input
        )
    }

    /// The entry made of the file as it is added to a video, as the app makes it.
    func entered(_ url: URL, _ settings: DataInputSettings, timed: Bool, into name: String) throws -> LogbookEntry {
        let (loaded, input) = try video(url, settings)
        let session = try #require(loaded.sessions[input.id])
        var request = ProjectLogbook.Request(url: url, session: session, runLines: RunLines(settings))
        request.recorded = loaded.asRecorded([input.id])[input.id]
        #expect((request.recorded != nil) == session.positionsWorkedOn)
        if timed {
            request.timed = TimedFile(
                of: session, at: url, settings: settings, mappings: AttributeMappingResolver(), tracks: files.tracks)
        }
        return try ProjectLogbook.enter(request, into: Logbook(directory: files.directory.appending(path: name))).entry
    }

    /// All of an entry that says when something was: nothing of how fast.
    struct Times: Equatable {
        let laps: [LogbookEntry.LapRecord]
        let figures: [Double?]
        let best: Int?
        let lines: RunLines?
        let timing: SessionTiming?

        init(_ entry: LogbookEntry) {
            laps = entry.laps.map { lap in
                var lap = lap
                (lap.topSpeed, lap.minSpeed) = (nil, nil)
                return lap
            }
            figures = [entry.bestLap, entry.optimalLap, entry.fastestRollingLap, entry.distanceMeters]
            (best, lines, timing) = (entry.bestLapNumber, entry.runLines, entry.lapTiming)
        }
    }

    static func worked(_ settings: DataInputSettings, _ seconds: Double, _ hertz: Double? = nil) -> DataInputSettings {
        var settings = settings
        (settings.smoothingSeconds, settings.resampleHertz) = (seconds, hertz)
        return settings
    }

    // MARK: - Entering a file

    @Test(arguments: Kind.allCases, [false, true])
    func itEntersTheLapsItWouldWithoutTheSmoothing(kind: Kind, timed: Bool) throws {
        defer { forget() }
        let (url, settings) = try file(kind)
        let plain = try entered(url, settings, timed: timed, into: "plain")
        for (seconds, hertz) in [(1, nil), (3, nil), (0, 4), (1.5, 7)] as [(Double, Double?)] {
            let smoothing = Self.worked(settings, seconds, hertz)
            let entry = try entered(url, smoothing, timed: timed, into: "\(seconds) \(hertz ?? 0)")
            #expect(Times(entry) == Times(plain), "\(seconds) s, \(hertz ?? 0) Hz")
        }
    }

    /// Without this the test above could compare a drive that no smoothing moves.
    @Test(arguments: [Kind.ownLine, .ownLineTrimmed, .runs])
    func theVideosOwnLapsAreNotThose(kind: Kind) throws {
        defer { forget() }
        let (url, settings) = try file(kind)
        let plain = try ProjectCompiler.importData(at: url, settings: settings)
        try #require(plain.laps.listed.contains { $0.isComplete })
        let smoothed = try ProjectCompiler.importData(at: url, settings: Self.worked(settings, 3))
        #expect(smoothed.laps != plain.laps && smoothed.positionsWorkedOn)
    }

    /// Its speeds are the video's, and so due where the Logbook has the session read another way.
    @Test func theFiguresAreDueForTheLogbooksOwnReading() throws {
        defer { forget() }
        let (url, settings) = try file(.ownLine)
        let entry = try entered(url, Self.worked(settings, 1), timed: false, into: "one")
        #expect(entry.figuresMappingKey == SessionReadingKeys.smoothing(1))
        #expect(Array(LogbookMappings().due(in: [entry]).keys) == [entry.id])
        // Its file gone before it could be read as recorded, it is entered as the video has it, and due whatever the
        // Logbook reads it with.
        let session = try ProjectCompiler.importData(at: url, settings: Self.worked(settings, 1))
        let video = try LogbookEntry.make(session: session, file: url, importerID: "racerender-csv", circuitID: nil)
        #expect(video.figuresMappingKey != entry.figuresMappingKey && video.figuresMappingKey != nil)
    }

    // MARK: - Runs placed in the video

    static func moved(_ lines: RunLines) -> RunLines {
        var lines = lines
        lines.finish.halfWidthMeters += 5
        return lines
    }

    /// Of a file with laps of its own, and of one that has them from the Logbook: the finish moved, then taken out.
    @Test(arguments: [false, true]) func runsPlacedInItAreTimedAsRecorded(follows: Bool) async throws {
        defer { forget() }
        let first = try await files.add(RunImportTests.vbo)
        let lines = try #require(first.runLines)
        let logbook = files.logbook
        var written: [[Times]] = []
        for (seconds, hertz) in [(0, nil), (3, nil), (1, 4)] as [(Double, Double?)] {
            try logbook.save(first)
            var settings = Self.worked(
                DataInputSettings(lapLine: lines.start, runFinishLine: lines.finish), seconds, hertz)
            settings.importerID = first.file.importerID
            settings.logbookEntryID = first.id
            settings.followsLogbookLaps = follows
            var (loaded, input) = try video(RunImportTests.vbo, settings)
            var agreed = RunAgreements()
            agreed.look(at: loaded.project)
            agreed.agree(on: lines, of: input.id)
            #expect(loaded.runsToReadAsRecorded(agreed: agreed, in: logbook).isEmpty, "nothing was changed")
            var steps: [Times] = []
            for finish in [Self.moved(lines).finish, nil] {
                settings.runFinishLine = finish
                input.kind = .data(settings)
                loaded.project.inputs = [input]
                loaded.sessions[input.id] = try ProjectCompiler.importData(at: RunImportTests.vbo, settings: settings)
                let due = loaded.runsToReadAsRecorded(agreed: agreed, in: logbook)
                #expect(due == (seconds > 0 ? [input.id] : []))
                if seconds > 0 {
                    // Not read as recorded yet: nothing is written, and it is still to be.
                    let before = try #require(logbook.entry(id: first.id))
                    #expect(!keep(loaded, input, recorded: [:], &agreed))
                    #expect(logbook.entry(id: first.id) == before)
                    #expect(loaded.runsToReadAsRecorded(agreed: agreed, in: logbook) == due)
                }
                #expect(keep(loaded, input, recorded: loaded.asRecorded(due), &agreed))
                #expect(loaded.runsToReadAsRecorded(agreed: agreed, in: logbook).isEmpty)
                let now = try #require(logbook.entry(id: first.id))
                #expect(now.isRuns == (finish != nil) && !now.laps.isEmpty)
                steps.append(Times(now))
            }
            written.append(steps)
        }
        #expect(written[1] == written[0] && written[2] == written[0])
    }

    /// Writes the runs as the editor does after a compile. Returns whether anything was.
    private func keep(
        _ loaded: ProjectCompiler.LoadedProject, _ input: Input, recorded: [InputID: TelemetrySession],
        _ agreed: inout RunAgreements
    ) -> Bool {
        guard let settings = input.dataSettings, settings.followsLogbookLaps else {
            return ProjectLogbook.keepRuns(
                of: loaded.project, read: loaded, recorded: recorded, agreed: &agreed, in: files.logbook,
                tracks: files.tracks)
        }
        guard var entry = settings.logbookEntryID.flatMap({ files.logbook.entry(id: $0) }),
            let session = recorded[input.id] ?? loaded.sessions[input.id],
            ProjectLogbook.keep(
                runsOf: settings, read: session, on: &entry, in: files.logbook, tracks: files.tracks),
            (try? files.logbook.save(entry)) != nil
        else { return false }
        agreed.agree(on: RunLines(settings), of: input.id)
        return true
    }
}

/// The key of a reading that only smooths.
enum SessionReadingKeys {
    static func smoothing(_ seconds: Double) -> String {
        SessionReading(mapping: .init(), processing: DataProcessing(smoothingSeconds: seconds)).figuresKey
    }
}

extension LogbookMappingReadingTests {
    // MARK: - A file added to the Logbook

    /// Onto a car that smooths its data: the speeds are smoothed at once, and the times are the file's.
    @Test func aFileAddedToACarThatSmoothsHasItsTimesAsRecorded() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try copy()
        _ = await TrackDayImport.run([url], into: logbook, car: "Red")
        let plain = try #require(logbook.entries().first)
        try logbook.remove(id: plain.id)
        try logbook.changeMappings([
            LogbookMappingEdit(
                at: .car("Red"), from: DataProcessing(),
                to: DataProcessing(resampleHertz: 5, smoothingSeconds: 2))
        ])
        _ = await TrackDayImport.run([url], into: logbook, car: "Red")
        let entry = try #require(logbook.entries().first)
        #expect(SmoothingVideoTests.Times(entry) == SmoothingVideoTests.Times(plain) && entry.completeLapCount > 1)
        #expect(try #require(entry.topSpeed) < #require(plain.topSpeed))
        #expect(entry.figuresMappingKey == logbook.mappings().reading(for: entry).figuresKey)
        #expect(entry.figuresMappingKey != nil && logbook.mappings().due(in: [entry]).isEmpty)
    }
}
