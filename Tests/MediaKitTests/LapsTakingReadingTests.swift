import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// A file with laps of its own takes its session's (#934): what the video has once it is done, and what the question
/// says of it. That it says all there is to say is `LapsQuestionReadingTests`.
@Suite("A file that takes its session's laps (#934)", .serialized)
struct LapsTakingReadingTests {
    let saved = Schema21ProjectTests()
    var files: FileTimingTests { saved.files }

    private func take(
        _ input: InputID, in project: Project, at location: ProjectLocation, remembered: ClosedRange<Int>? = nil
    ) async throws -> (before: ProjectCompiler.LoadedProject, taking: LapsTaking) {
        try await LapsReadBothWays(files: files).take(input, in: project, at: location, remembered: remembered)
    }

    private func retime(_ entries: [LogbookEntry]) throws {
        try LapsQuestionReadingTests.retime(entries, in: files)
    }

    // MARK: - Once taken

    @Test func itHasTheLapsTheLogbookListsAndSaysSo() async throws {
        defer { files.forget() }
        try retime(try saved.fillLogbook())
        var project = try Schema21ProjectTests.location.load()
        let id = project.dataInputs[0].id
        Self.skipACrossing(on: id, in: &project)
        project.export.range = .laps(first: 2, last: 3)
        let (before, taking) = try await take(id, in: project, at: Schema21ProjectTests.location, remembered: 1...2)
        let settings = try #require(taking.project.input(id)?.dataSettings)
        let entry = try #require(settings.logbookEntryID.flatMap { files.logbook.entry(id: $0) })
        #expect(settings.followsLogbookLaps)
        let (was, now) = (try #require(before.sessions[id]), try #require(taking.loaded.sessions[id]))
        #expect(try now.laps == files.read(entry).laps && now.laps != was.laps)
        #expect(taking.question.timing == .circuit && taking.question.laps != nil)
        #expect(taking.question.sectors?.now.mode == .manual && taking.question.turns != nil)
        #expect(before.project.input(id)?.dataSettings?.followsLogbookLaps == false)
        // The laps that were to be exported are the same ones.
        #expect(taking.remembered == 2...3 && taking.project.export.range == .laps(first: 3, last: 4))
        #expect(taking.question.exported == .init(was: 1...2, now: 2...3))
        // The other file of the video is as it was.
        #expect(taking.project.dataInputs[1] == project.dataInputs[1])
        // Asked again, it has nothing more to say.
        let (_, again) = try await take(id, in: taking.project, at: Schema21ProjectTests.location)
        #expect(again.question.isEmpty && again.project == taking.project)
    }

    /// The laps the video names are found by when they were driven, and one that is not there says so.
    @Test func theLapsItNamesKeepTheirPlace() async throws {
        defer { files.forget() }
        try retime(try saved.fillLogbook())
        var project = try Schema21ProjectTests.location.load()
        let id = project.dataInputs[0].id
        Self.skipACrossing(on: id, in: &project)
        project.coaching = CoachingSettings(dataInputID: id, lap: 1, reference: .lap(2))
        let (before, taking) = try await take(id, in: project, at: Schema21ProjectTests.location)
        let (was, now) = (try #require(before.sessions[id]), try #require(taking.loaded.sessions[id]))
        let carry = LapCarry(from: was, to: now)
        #expect(carry.number(of: 1) == 2 && carry.number(of: 2) == 3)
        #expect(taking.project.coaching?.lap == 2 && taking.project.coaching?.reference == .lap(3))
        #expect(
            taking.question.named == [
                LapsQuestion.NamedLap(use: .coached, was: 1, now: 2),
                LapsQuestion.NamedLap(use: .reference, was: 2, now: 3),
            ])
    }

    /// The lap of another session it is read against was chosen by its number in that session's file.
    @Test func theLapOfAnotherSessionIsFoundThereAsTheLogbookListsIt() async throws {
        defer { files.forget() }
        var other = try #require(try saved.fillLogbook().last)
        var line = try FileTimingTests.line(at: 90)
        line.ignoreFirstCrossings = 1
        let outcome = LogbookReferences.retime(
            &other, by: .own(line), through: LogbookMappings(), tracks: files.tracks)
        try #require(outcome == .read)
        try files.logbook.save(other)
        let project = try Schema21ProjectTests.location.load()
        let id = project.dataInputs[0].id
        #expect(project.coaching?.reference == .logbook(entryID: other.id, lap: 2))
        let (before, taking) = try await take(id, in: project, at: Schema21ProjectTests.location)
        #expect(taking.project.coaching?.reference == .logbook(entryID: other.id, lap: 1))
        let windows = [before, taking.loaded].map { $0.coaching[id]?.reference.window }
        let (was, now) = (try #require(windows[0]), try #require(windows[1]))
        #expect((now.start...now.end).contains((was.start + was.end) / 2))
        #expect(taking.question.reference?.was?.number == 2 && taking.question.reference?.now?.number == 1)
        #expect(taking.question.referenceSession == other.nameAndTime)
    }

    /// The circuit's line is nowhere near where this file was driven.
    @Test func lapsThatAreNotThereAnyMoreAreSaidToGo() async throws {
        defer { files.forget() }
        try retime(try saved.fillLogbook())
        var project = try Schema21ProjectTests.location.load()
        let (id, video) = (project.dataInputs[1].id, project.inputs[0].id)
        func side(_ lap: Int) -> LapComparisonSettings.Side { .init(dataInputID: id, videoInputID: video, lap: lap) }
        project.lapComparison = LapComparisonSettings(lap: side(1), comparedLap: side(2))
        project.coaching = CoachingSettings(dataInputID: id, lap: 3)
        let (_, taking) = try await take(id, in: project, at: Schema21ProjectTests.location)
        #expect(taking.question.laps?.now.timed.isEmpty == true)
        #expect(taking.project.lapComparison == nil && taking.project.coaching?.lap == nil)
        #expect(
            taking.question.named == [
                LapsQuestion.NamedLap(use: .coached, was: 3, now: nil),
                LapsQuestion.NamedLap(use: .compared, was: 1, now: nil, hasBest: false),
                LapsQuestion.NamedLap(use: .compared, was: 2, now: nil, hasBest: false),
            ])
    }

    /// A car that crossed the line on its way out, which this video counted from the second time on.
    private static func skipACrossing(on input: InputID, in project: inout Project) {
        guard let index = project.inputs.firstIndex(where: { $0.id == input }) else { return }
        project.inputs[index].changeDataSettings { $0.lapLine?.ignoreFirstCrossings = 1 }
    }

    /// The Logbook has it as the video does: nothing to ask, and it follows from then on.
    @Test func aFileTimedAlikeHasNothingToAskAbout() async throws {
        defer { files.forget() }
        _ = try saved.fillLogbook()
        var project = try Schema21ProjectTests.location.load()
        let id = project.dataInputs[1].id
        let session = try #require(project.input(id)?.dataSettings?.logbookEntryID)
        let entry = try #require(files.logbook.entry(id: session))
        let index = try #require(project.inputs.firstIndex { $0.id == id })
        project.inputs[index].changeDataSettings {
            $0.sectors = SectorSpec()
            $0.circuitID = entry.circuitID
        }
        project.displayObjects.removeAll { $0.inputID == id }
        let (_, taking) = try await take(id, in: project, at: Schema21ProjectTests.location)
        #expect(taking.question.isEmpty, "\(taking.question)")
        #expect(taking.project.input(id)?.dataSettings?.followsLogbookLaps == true)
    }

    /// A video made today and saved as schema 19 did, which is what `LogbookLapsOfferUITests` opens: the same.
    @Test func aVideoOfTodaySavedAsAnEarlierVersionReadsAlike() async throws {
        defer { files.forget() }
        try files.save(line: nil)
        let entry = try await files.add(FileTimingTests.counted)
        let setup = try #require(
            SessionLapSetup(of: entry, definition: LogbookReferences.definition(for: entry, in: files.tracks)))
        var settings = DataInputSettings()
        (settings.importerID, settings.logbookEntryID) = (entry.file.importerID, entry.id)
        let input = Input(label: "d", source: MediaReference(path: entry.file.path), kind: .data(settings))
        var project = Project(inputs: [input])
        project.useLogbookLaps(input.id, setup: setup)
        project.schemaVersion = 19
        let earlier = try Project.decode(try project.encoded())
        #expect(earlier.input(input.id)?.dataSettings?.followsLogbookLaps != true)
        let location = ProjectLocation(files.directory.appending(path: "x.onboardproj"))
        let (_, taking) = try await take(input.id, in: earlier, at: location)
        #expect(taking.question.isEmpty, "\(taking.question)")
    }

    /// Undo and Redo put a whole project back. Neither starts to follow or to stop by itself, neither writes the
    /// session, and each reads as it did.
    @Test func undoAndRedoOfItAreWholeProjects() async throws {
        defer { files.forget() }
        let entries = try saved.fillLogbook()
        try retime(entries)
        let own = try Schema21ProjectTests.location.load()
        let id = own.dataInputs[0].id
        let (before, taking) = try await take(id, in: own, at: Schema21ProjectTests.location)
        var agreed = RunAgreements()
        agreed.look(at: own)
        for (project, read) in [(taking.project, taking.loaded), (own, before), (taking.project, taking.loaded)] {
            // What the export sheet remembers is by the numbers before.
            let turned = agreed.look(at: project)
            #expect(turned)
            var opened = try Project.decode(try project.encoded())
            #expect(opened == project)
            let changes = opened.followLaps { session in
                files.logbook.entry(id: session).flatMap {
                    SessionLapSetup(of: $0, definition: LogbookReferences.definition(for: $0, in: files.tracks))
                }
            }
            #expect(changes.isEmpty && opened == project)
            let wrote = ProjectLogbook.keepRuns(
                of: project, read: read, recorded: [:], agreed: &agreed, in: files.logbook,
                tracks: files.tracks)
            #expect(!wrote)
            let again = try await saved.load(project)
            #expect(again.sessions[id]?.laps == read.sessions[id]?.laps)
            #expect(again.sessions[id]?.sectors == read.sessions[id]?.sectors)
        }
    }
}
