import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// A video whose data follows its session's laps in the Logbook, through the files (#934): the laps and sectors
/// it has itself, and those of another session it is read against (#994).
@Suite("A video that follows the Logbook has its laps (#934, #994)", .serialized)
struct VideoLapsReadingTests {
    let files = FileTimingTests()
    var logbook: Logbook { files.logbook }

    func setup(_ entry: LogbookEntry) -> SessionLapSetup? {
        SessionLapSetup(of: entry, definition: LogbookReferences.definition(for: entry, in: files.tracks))
    }

    /// The file of `entry` in a video, which draws the delta to the personal best and is coached against
    /// `lap` of `other`.
    func video(
        of entry: LogbookEntry, follows: Bool = true, against other: LogbookEntry? = nil, lap: Int? = nil
    ) throws -> Project {
        var settings = DataInputSettings()
        settings.importerID = entry.file.importerID
        settings.logbookEntryID = entry.id
        settings.followsLogbookLaps = follows
        settings.circuitID = entry.circuitID
        let input = Input(label: "d", source: MediaReference(path: entry.file.path), kind: .data(settings))
        let timer = DisplayObject(
            label: "D", inputID: input.id, frame: .full,
            kind: .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest)))
        var project = Project(inputs: [input], displayObjects: [timer])
        if let other {
            project.coaching = CoachingSettings(dataInputID: input.id, reference: .logbook(entryID: other.id, lap: lap))
            project.displayObjects.append(
                DisplayObject(
                    label: "C", inputID: input.id, frame: .full, kind: .cornerCallout(CornerCalloutParams())))
        }
        _ = project.followLaps { logbook.entry(id: $0).flatMap(setup) }
        return project
    }

    func load(
        _ project: Project, reusing previous: ProjectCompiler.LoadedProject? = nil
    ) async throws -> ProjectCompiler.LoadedProject {
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(logbook.directory) {
            try await ProjectCompiler.$scopedTrackLibrary.withValue(files.tracks) {
                let loaded = try await ProjectCompiler.load(
                    project, location: ProjectLocation(files.directory.appending(path: "x.onboardproj")),
                    reusing: previous, globalAttributeMappings: AttributeMappingTable())
                #expect(loaded.problems.isEmpty)
                return loaded
            }
        }
    }

    func session(_ loaded: ProjectCompiler.LoadedProject) throws -> TelemetrySession {
        try #require(loaded.sessions.values.first)
    }

    // MARK: - Its own laps

    /// Counted by the logger, timed by the circuit's line, or by the start gate the file recorded, at a circuit
    /// with sectors of its own.
    @Test(arguments: FileTimingTests.Kind.allCases)
    func aFollowerHasTheLapsAndSectorsOfItsSession(kind: FileTimingTests.Kind) async throws {
        defer { files.forget() }
        try files.save(
            line: try FileTimingTests.line(at: 20), turns: try FileTimingTests.turns(),
            sectors: SectorSpec(mode: .equalDistance, count: 4))
        let url =
            switch kind {
            case .counted: FileTimingTests.counted
            case .lapless: try files.lapless()
            case .gated: FileTimingTests.gated
            }
        let entry = try await files.add(url)
        let project = try video(of: entry)
        let mine = try session(try await load(project))
        let theirs = try files.read(entry)
        #expect(mine.laps == theirs.laps && mine.laps.contains(where: \.isComplete))
        #expect(mine.sectors == theirs.sectors && mine.sectors?.count == 4)
        #expect(mine.turnNames == theirs.turnNames && !mine.turnNames.isEmpty)
        // On a Mac with neither that Logbook nor those circuits, and from the command line.
        try FileManager.default.removeItem(at: logbook.directory)
        try FileManager.default.removeItem(at: files.tracks.directory)
        let there = try session(try await load(try Project.decode(project.encoded())))
        #expect(there.laps == mine.laps && there.sectors == mine.sectors && there.turnNames == mine.turnNames)
    }

    /// The gate a file recorded times only a file that follows: any other is timed as every video timed it.
    @Test func aGateTimesNoFileThatDoesNotFollow() async throws {
        defer { files.forget() }
        let entry = try await files.add(FileTimingTests.gated)
        try #require(entry.completeLapCount > 1 && entry.lapTiming?.source == .file)
        #expect(try session(try await load(try video(of: entry, follows: false))).laps.isEmpty)
        #expect(try !session(try await load(try video(of: entry))).laps.isEmpty)
    }

    /// A course with its start and finish in the file is in runs in the Logbook, and in a video that follows: drawn
    /// as in one given the same two lines by hand.
    @Test func aFollowerOfASessionInRunsIsTimedInThem() async throws {
        defer { files.forget() }
        let entry = try await files.add(RunImportTests.vbo)
        let lines = try #require(entry.runLines)
        var project = try video(of: entry)
        let clip = TrackDayImportTests.fixtures.appending(path: "test-3s.mp4")
        project.inputs.append(Input(label: "c", source: MediaReference(path: clip.path), kind: .video(.init())))
        let input = try #require(project.dataInputs.first?.id)
        for kind in [DisplayObjectKind.timer(TimerParams(mode: .currentLap)), .lapCounter(LapCounterParams())] {
            project.displayObjects.append(DisplayObject(label: "T", inputID: input, frame: .full, kind: kind))
        }
        var byHand = project
        for index in byHand.inputs.indices {
            byHand.inputs[index].changeDataSettings {
                ($0.followsLogbookLaps, $0.lapLine, $0.runFinishLine) = (false, lines.start, lines.finish)
            }
        }
        let (now, before) = (try await load(project), try await load(byHand))
        #expect(try session(now).laps.areRuns && session(now).laps.listed.map(\.number) == [1, 2, 3])
        #expect(try session(now).laps == files.read(entry).laps && session(now).laps == session(before).laps)
        try await Schema18ProjectTests.expectTheSameFrames(now, as: before, at: [0.3])
        // The Logbook has it in laps again: so has the video.
        var inLaps = entry
        (inLaps.runLines, inLaps.lapTiming) = (nil, .own(lines.start))
        try logbook.save(inLaps)
        #expect(project.followLaps { logbook.entry(id: $0).flatMap(setup) }.first?.parts == [.laps])
        #expect(try !session(try await load(project)).laps.areRuns)
    }

    @Test func anotherLineIsTakenAndRead() async throws {
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        var project = try video(of: entry)
        let first = try await load(project)
        let outcome = LogbookReferences.retime(
            &entry, by: .own(try FileTimingTests.line(at: 60)), through: LogbookMappings(), tracks: files.tracks)
        try #require(outcome == .read)
        try logbook.save(entry)
        #expect(project.followLaps { logbook.entry(id: $0).flatMap(setup) }.first?.parts.contains(.laps) == true)
        #expect(ProjectCompiler.needsRecompile(from: first.project, to: project))
        let second = try await load(project, reusing: first)
        #expect(try session(second).laps == files.read(entry).laps)
        #expect(try session(second).laps != session(first).laps)
    }

    /// What `onboard render` does with a saved video, and any Mac before the editor has opened it: the Logbook
    /// has another line, sectors and turns for the session since, and the copy in the project is what is drawn.
    /// Taking those is the editor's alone, which writes them to the project: a render that took them would differ
    /// from the video on screen, with nothing saved to say so.
    @Test func aRenderDrawsTheCopyInTheProject() async throws {
        defer { files.forget() }
        try files.save(line: try FileTimingTests.line(at: 20), turns: try FileTimingTests.turns())
        var entry = try await files.add(try files.lapless())
        var project = try video(of: entry)
        let input = try #require(project.dataInputs.first?.id)
        for kind in [DisplayObjectKind.timer(TimerParams(mode: .currentLap)), .sectorPanel(SectorPanelParams())] {
            project.displayObjects.append(DisplayObject(label: "T", inputID: input, frame: .full, kind: kind))
        }
        let clip = TrackDayImportTests.fixtures.appending(path: "test-3s.mp4")
        project.inputs.append(Input(label: "c", source: MediaReference(path: clip.path), kind: .video(.init())))
        let location = ProjectLocation(files.directory.appending(path: "saved.onboardproj"))
        try location.save(project)
        let before = try await load(try location.load())
        #expect(try session(before).laps == files.read(entry).laps)

        let (line, sectors) = (try FileTimingTests.line(at: 60), SectorSpec(mode: .equalDistance, count: 5))
        try files.save(line: line, sectors: sectors)
        let outcome = LogbookReferences.retime(
            &entry, by: .circuit(line, sectors: sectors), through: LogbookMappings(), tracks: files.tracks)
        try #require(outcome == .read)
        try logbook.save(entry)

        let after = try await load(try location.load())
        let (then, now) = (try session(before), try session(after))
        #expect(now.laps == then.laps && now.sectors == then.sectors && now.turnNames == then.turnNames)
        #expect(try now.laps != files.read(entry).laps)
        try await Schema18ProjectTests.expectTheSameFrames(after, as: before)
        // The editor takes them, and then they are drawn.
        var opened = try location.load()
        #expect(opened.followLaps { logbook.entry(id: $0).flatMap(setup) }.count == 1)
        #expect(try session(try await load(opened)).laps == files.read(entry).laps)
    }

    // MARK: - A lap of another session (#994)

    /// Two visits: one with the best lap at the circuit, from a file without laps that the circuit's line times,
    /// and this one.
    func visits() async throws -> (best: LogbookEntry, own: LogbookEntry) {
        try files.save(line: try FileTimingTests.line(at: 20))
        let best = try await files.add(try files.lapless())
        try #require(best.lapTiming?.source == .circuit && best.completeLapCount > 2)
        let url = files.directory.appending(path: "own.csv")
        try (Data(contentsOf: FileTimingTests.counted) + Data("# own\n".utf8)).write(to: url)
        var own = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv",
            circuitID: best.circuitID, car: best.car)
        own.lapTiming = .file(sectors: SectorSpec())
        own.bestLap = own.bestLap.map { $0 + 9 }
        try logbook.save(own)
        return (best, try #require(logbook.entry(id: own.id)))
    }

    @Test func aFollowerIsReadAgainstALapTheLineTimed() async throws {
        defer { files.forget() }
        let (best, own) = try await visits()
        let listed = try files.read(best)
        for number in [nil, 2] {
            let loaded = try await load(try video(of: own, against: best, lap: number))
            let id = try #require(loaded.project.dataInputs.first?.id)
            let wanted = try #require(number ?? best.bestLapNumber)
            let lap = try #require(listed.laps.first { $0.number == wanted })
            #expect(loaded.coaching[id]?.reference.window == LapProfile(lap: lap, in: listed)?.window)
            #expect(loaded.coaching[id]?.referencePhrase.hasSuffix("lap \(wanted)") == true)
            let quickest = try #require(listed.laps.first { $0.number == best.bestLapNumber })
            #expect(loaded.personalBests[id]?.window == LapProfile(lap: quickest, in: listed)?.window)
        }
        // One with laps of its own draws neither, as it did.
        let without = try await load(try video(of: own, follows: false, against: best))
        #expect(without.personalBests.isEmpty)
        #expect(without.coachingHolders.isEmpty)
    }

    /// The number is the Logbook's, where the file counts its laps otherwise.
    @Test func aLapNamedInAFollowerIsTheLogbooksLapOfThatNumber() async throws {
        defer { files.forget() }
        var (best, own) = try await visits()
        best.file = own.file
        let outcome = LogbookReferences.retime(
            &best, by: .own(try FileTimingTests.line(at: 60)), through: LogbookMappings(), tracks: files.tracks)
        try #require(outcome == .read)
        try logbook.save(best)
        let lap = try #require(try files.read(best).laps.first { $0.number == 2 })
        let counted = try #require(
            FormatDetector.importSession(at: FileTimingTests.counted).laps.first { $0.number == 2 })
        for (follows, wanted) in [(true, lap), (false, counted)] {
            let loaded = try await load(try video(of: own, follows: follows, against: best, lap: 2))
            let window = try #require(loaded.coaching.values.first?.reference.window)
            #expect(abs(window.start - wanted.start) < 0.01, "follows: \(follows)")
        }
    }

    /// The other session is timed by another line, or a lap of it is left out, while the video is open: nothing
    /// in the video changes with it, and the lap is read again all the same.
    @Test func thatLapIsReadAgainWhenItsSessionIsTimedAnotherWay() async throws {
        defer { files.forget() }
        var (best, own) = try await visits()
        let project = try video(of: own, against: best)
        let first = try await load(project)
        let id = try #require(project.dataInputs.first?.id)
        let again = try await load(project, reusing: first)
        #expect(again.coaching[id]?.reference.window == first.coaching[id]?.reference.window)
        let outcome = LogbookReferences.retime(
            &best, by: .own(try FileTimingTests.line(at: 100)), through: LogbookMappings(), tracks: files.tracks)
        try #require(outcome == .read)
        try logbook.save(best)
        let moved = try await load(project, reusing: again)
        #expect(moved.coaching[id]?.reference.window != first.coaching[id]?.reference.window)
        #expect(moved.personalBests[id]?.window != first.personalBests[id]?.window)
        let quickest = try #require(best.bestLapNumber)
        let isMarked = best.markLap(quickest, as: .traffic, in: try files.read(best))
        try #require(isMarked && best.bestLapNumber != quickest)
        try logbook.save(best)
        let marked = try await load(project, reusing: moved)
        #expect(marked.coaching[id]?.reference.window != moved.coaching[id]?.reference.window)
        #expect(marked.personalBests[id]?.window != moved.personalBests[id]?.window)
    }

    /// What a compile goes by to read such a lap again. The turns name its corners, and a session with nothing noted
    /// has its laps found by the lines its circuit has: a change to either alone is another reading.
    @Test func theCircuitsTurnsAndLinesArePartOfTheReading() async throws {
        defer { files.forget() }
        let (best, own) = try await visits()
        let input = try #require(try video(of: own, against: best).dataInputs.first)
        func reading(_ entry: LogbookEntry) throws -> LogbookLapReading {
            try #require(
                LogbookLapReading(
                    of: entry, for: input, in: logbook, allSessions: AttributeMappingTable(), tracks: files.tracks))
        }
        var unnoted = best
        unnoted.lapTiming = nil
        let (first, found) = (try reading(best), try reading(unnoted))
        #expect(try first == reading(best) && found == reading(unnoted) && first != found)
        // Another line at the circuit: the noted session keeps its own.
        try files.save(line: try FileTimingTests.line(at: 100))
        #expect(try reading(best) == first)
        #expect(try reading(unnoted) != found)
        // The turns alone.
        let lines = try reading(unnoted)
        try files.save(line: try FileTimingTests.line(at: 100), turns: try FileTimingTests.turns())
        #expect(try reading(best) != first)
        #expect(try reading(unnoted) != lines)
    }

    /// Following the laps alone, a video reads the other session with no mapping, and says so.
    @Test func followingTheLapsIsNotFollowingTheMapping() async throws {
        defer { files.forget() }
        let (best, own) = try await visits()
        var project = try video(of: own, against: best)
        #expect(try await load(project).logbookLapKeys.isEmpty)
        project.inputs[0].changeDataSettings { $0.logbookMapping = AttributeMappingTable() }
        #expect(try await load(project).logbookLapKeys.keys.map(\.self) == [best.id])
    }
}
