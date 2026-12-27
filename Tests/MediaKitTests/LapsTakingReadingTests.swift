import Foundation
import Importers
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// A file with laps of its own takes its session's, read both ways (#934): that the question names all that changes
/// and nothing that does not, and what the video has once it is done.
@Suite("Reading a file both ways for its session's laps (#934)", .serialized)
struct LapsTakingReadingTests {
    enum Flag: CaseIterable { case none, firstLap, cornersPerLap, cornersOnlyDropped, all }

    let saved = Schema21ProjectTests()
    var files: FileTimingTests { saved.files }

    func inPlace<Value: Sendable>(_ body: () async throws -> Value) async throws -> Value {
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(files.logbook.directory) {
            try await ProjectCompiler.$scopedTrackLibrary.withValue(files.tracks) { try await body() }
        }
    }

    func take(
        _ input: InputID, in project: Project, at location: ProjectLocation, remembered: ClosedRange<Int>? = nil
    ) async throws -> (before: ProjectCompiler.LoadedProject, taking: LapsTaking) {
        let id = try #require(project.input(input)?.dataSettings?.logbookEntryID)
        let entry = try #require(files.logbook.entry(id: id))
        let setup = try #require(
            SessionLapSetup(of: entry, definition: LogbookReferences.definition(for: entry, in: files.tracks)))
        return try await inPlace {
            let before = try await ProjectCompiler.load(
                project, location: location, globalAttributeMappings: AttributeMappingTable())
            let request = LapsTaking.Request(input, setup: setup, timing: entry.lapTiming, remembered: remembered)
            let taking = try await LapsTaking.read(
                request, in: project, location: location, reusing: before,
                globalAttributeMappings: AttributeMappingTable())
            return (before, try #require(taking))
        }
    }

    static func set(_ flag: Flag, on input: InputID, in project: inout Project) {
        guard let index = project.inputs.firstIndex(where: { $0.id == input }) else { return }
        project.inputs[index].changeDataSettings {
            if flag == .firstLap || flag == .all { $0.legacyFirstLap = true }
            if flag == .cornersPerLap || flag == .all { $0.legacyCornersPerLap = true }
            if flag == .cornersOnlyDropped || flag == .all { $0.legacyCornersOnlyDropped = true }
        }
    }

    // MARK: - All that changes

    /// Every difference between two readings, by the word for the line of the question that is to name it. One that
    /// none of the lines is about has a word of its own, which no question has.
    static func differences(
        _ was: ProjectCompiler.LoadedProject, _ now: ProjectCompiler.LoadedProject, _ id: InputID
    ) throws -> Set<String> {
        let (old, new) = (try #require(was.sessions[id]), try #require(now.sessions[id]))
        var found: Set<String> = []
        func note(_ word: String, _ differs: Bool) { if differs { found.insert(word) } }
        note("laps", old.laps.map(LapMoments.init) != new.laps.map(LapMoments.init))
        note("laps", old.laps.map(\.number) != new.laps.map(\.number))
        note("pause", (new.timeRange?.upperBound ?? 0) > (old.timeRange?.upperBound ?? 0) + 0.001)
        // Of the laps that both have: a lap that is another one is named with the laps.
        let (ends, newEnds) = (LapsQuestion.sectorEnds(of: old), LapsQuestion.sectorEnds(of: new))
        note("sectors", ends.contains { lap, times in newEnds[lap].map { $0 != times } ?? false })
        note("sectors", old.sectors?.count != new.sectors?.count)
        func labels(_ session: TelemetrySession) -> [String] { LapsQuestion.corners(of: session).map(\.label) }
        note("turns", labels(old) != labels(new))
        note("turns", old.turnNames.map(\.label) != new.turnNames.map(\.label) || old.cornerLabels != new.cornerLabels)
        for (other, session) in was.sessions where other != id {
            note("another file", session.laps != now.sessions[other]?.laps)
        }
        for (other, best) in was.personalBests { note("best", best.moments != now.personalBests[other]?.moments) }
        note("best", Set(was.personalBests.keys) != Set(now.personalBests.keys))

        let (mine, taken) = (try #require(was.project.input(id)?.dataSettings), now.project.input(id)?.dataSettings)
        let its = try #require(taken)
        let areSameEdges =
            switch (mine.trackEdges, its.trackEdges) {
            case (nil, nil): true
            case (let one?, let other?): one.isSamePlaces(as: other)
            default: false
            }
        note("edges", !areSameEdges)
        note("circuit", LapsQuestion.circuit(mine, old) != LapsQuestion.circuit(its, new))
        // The settings that are none of the laps', the sectors' or the circuit's.
        var rest = its
        rest.takeLaps(mine)
        note("a setting", rest != mine)
        let (coached, coaching) = (was.project.coaching, now.project.coaching)
        note("named", coached?.lap != coaching?.lap)
        if case .logbook = coached?.reference, coached?.dataInputID == id {
            let windows = [was, now].map { $0.coaching[id]?.reference.window }
            note("reference", windows[0]?.start != windows[1]?.start || windows[0]?.end != windows[1]?.end)
        } else {
            note("named", coached?.reference != coaching?.reference)
        }
        note("named", was.project.lapComparison != now.project.lapComparison)
        note("export", was.project.export != now.project.export)
        note("an object", was.project.displayObjects != now.project.displayObjects)
        return found
    }

    /// What the question has a line about.
    static func named(_ question: LapsQuestion) -> Set<String> {
        let lines: [(String, Bool)] = [
            ("laps", question.laps != nil), ("pause", question.readsOn), ("sectors", question.sectors != nil),
            ("turns", question.turns != nil), ("edges", question.edges != nil), ("circuit", question.circuit != nil),
            ("named", !question.named.isEmpty), ("export", question.exported != nil),
            ("reference", question.reference != nil), ("best", question.personalBest != nil),
        ]
        return Set(lines.filter(\.1).map(\.0))
    }

    /// Both of the files of the project saved at schema 21, with each of the flags: one's session is timed as its file
    /// counts, or by the circuit's line and its gates with named turns.
    @Test(arguments: Flag.allCases, [false, true])
    func theQuestionNamesAllThatChanges(flag: Flag, byTheCircuit: Bool) async throws {
        defer { files.forget() }
        let entries = try saved.fillLogbook()
        if byTheCircuit { try retime(entries) }
        for index in 0...1 {
            var project = try Schema21ProjectTests.location.load()
            let id = project.dataInputs[index].id
            Self.set(flag, on: id, in: &project)
            let (before, taking) = try await take(id, in: project, at: Schema21ProjectTests.location)
            let unsaid = try Self.differences(before, taking.loaded, id).subtracting(Self.named(taking.question))
            #expect(unsaid.isEmpty, "file \(index), \(flag)")
        }
    }

    @Test(arguments: Flag.allCases)
    func soItDoesForTheProjectSavedAtSchema18(flag: Flag) async throws {
        defer { files.forget() }
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        var project = try Schema18ProjectTests.location.load()
        let input = try #require(project.dataInputs.first)
        let url = TrackDayImportTests.fixtures.appending(path: "racechrono-v3.csv")
        let session = try FormatDetector.importSession(at: url)
        var entry = try LogbookEntry.make(
            session: session, file: url, importerID: "racechrono-csv", circuitID: nil, car: "Red")
        entry.id = try #require(input.dataSettings?.logbookEntryID)
        entry.lapTiming = .file(sectors: SectorSpec(mode: .equalDistance, count: 2))
        try files.logbook.save(entry)
        Self.set(flag, on: input.id, in: &project)
        let (before, taking) = try await take(input.id, in: project, at: Schema18ProjectTests.location)
        let unsaid = try Self.differences(before, taking.loaded, input.id).subtracting(Self.named(taking.question))
        #expect(unsaid.isEmpty)
    }

    private func retime(_ entries: [LogbookEntry]) throws {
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
}

extension DataInputSettings {
    /// With all that `takeLaps` and the offer change as `other` has it.
    fileprivate mutating func takeLaps(_ other: DataInputSettings) {
        followsLogbookLaps = other.followsLogbookLaps
        (lapLine, runFinishLine, sectors) = (other.lapLine, other.runFinishLine, other.sectors)
        (circuitID, configuration) = (other.circuitID, other.configuration)
        (cornerLabels, turnNames, turnsSetByHand) = (other.cornerLabels, other.turnNames, other.turnsSetByHand)
        trackEdges = other.trackEdges
        (legacyFirstLap, legacyFirstRecordingOnly) = (other.legacyFirstLap, other.legacyFirstRecordingOnly)
        (legacyCornersPerLap, legacyCornersOnlyDropped) = (other.legacyCornersPerLap, other.legacyCornersOnlyDropped)
    }
}
