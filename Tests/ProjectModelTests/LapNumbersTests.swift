import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// The laps a video names by number, once its file is timed another way (#934): each is the lap driven then, or none.
@Suite("The laps a video names, once they are timed another way (#934)")
struct LapNumbersTests {
    static let file = InputID()
    static let other = InputID()

    /// Whole laps between `times`, numbered from `first`.
    static func session(_ times: [Double], first: Int = 1) -> TelemetrySession {
        let laps = zip(times, times.dropFirst()).enumerated().map { index, ends in
            Lap(number: first + index, start: ends.0, end: ends.1, isComplete: true)
        }
        return TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [], laps: laps)
    }

    /// The line is a third of a lap further on: the first of the old laps begins before it was first crossed.
    static let carry = LapCarry(
        from: session([0, 90, 180, 270, 360]), to: session([30, 120, 209, 300, 390]))

    @Test func aNumberIsThatOfTheLapDrivenInTheMiddleOfIt() {
        #expect([1, 2, 3, 4].map(Self.carry.number(of:)) == [1, 2, 3, 4])
        // Numbered from another lap on.
        let later = LapCarry(from: Self.session([0, 90, 180, 270]), to: Self.session([80, 170, 260]))
        #expect([1, 2, 3].map(later.number(of:)) == [nil, 1, 2])
    }

    @Test func aLapThatIsNotThereAnyMoreIsNone() {
        #expect(Self.carry.number(of: 9) == nil, "it stood for none")
        let gone = LapCarry(from: Self.session([0, 90, 180]), to: Self.session([]))
        #expect(gone.number(of: 1) == nil && gone.numberOrBest(of: 1) == 1)
    }

    static func project(
        lap: Int? = 1, _ reference: CoachingSettings.Reference, comparing: (Int, Int)? = nil
    ) -> Project {
        var project = Project(
            inputs: [file, other].map {
                Input(id: $0, label: "d", source: MediaReference(path: "x.csv"), kind: .data(DataInputSettings()))
            })
        var coaching = CoachingSettings(dataInputID: file, reference: reference)
        coaching.lap = lap
        project.coaching = coaching
        if let comparing {
            project.lapComparison = LapComparisonSettings(
                lap: .init(dataInputID: file, videoInputID: InputID(), lap: comparing.0),
                comparedLap: .init(dataInputID: other, videoInputID: InputID(), lap: comparing.1))
        }
        return project
    }

    /// The numbers one on, and the first lap gone; the second is the quickest.
    static let onward = LapCarry(from: session([0, 90, 180, 270]), to: session([80, 170, 250]))

    @Test func theLapCoachedAndTheOneItIsReadAgainstAreCarried() {
        var project = Self.project(lap: 3, .lap(2))
        #expect(project.namesLap(of: Self.file) && !project.namesLap(of: Self.other))
        project.carryLaps(of: Self.file, by: Self.onward)
        #expect(project.coaching?.lap == 2 && project.coaching?.reference == .lap(1))
        // Gone: no lap chosen, read against the best.
        project = Self.project(lap: 1, .lap(1))
        project.carryLaps(of: Self.file, by: Self.onward)
        #expect(project.coaching?.lap == nil && project.coaching?.reference == .sessionBest)
    }

    @Test func aLapOfAnotherFileOfTheVideoIsCarriedWithThatFile() {
        var project = Self.project(lap: nil, .otherInput(dataInputID: Self.other, lap: 3))
        #expect(!project.namesLap(of: Self.file) && project.namesLap(of: Self.other))
        let before = project
        project.carryLaps(of: Self.file, by: Self.onward)
        #expect(project == before)
        project.carryLaps(of: Self.other, by: Self.onward)
        #expect(project.coaching?.reference == .otherInput(dataInputID: Self.other, lap: 2))
        project = Self.project(lap: nil, .otherInput(dataInputID: Self.other, lap: 1))
        project.carryLaps(of: Self.other, by: Self.onward)
        #expect(project.coaching?.reference == .otherInput(dataInputID: Self.other, lap: 2), "the best one")
    }

    @Test func bothSidesOfComparedLapsAreCarriedEachWithItsFile() {
        var project = Self.project(lap: nil, .sessionBest, comparing: (3, 3))
        #expect(project.namesLap(of: Self.file) && project.namesLap(of: Self.other))
        project.carryLaps(of: Self.file, by: Self.onward)
        #expect(project.lapComparison?.lap.lap == 2 && project.lapComparison?.comparedLap.lap == 3)
        project.carryLaps(of: Self.other, by: Self.onward)
        #expect(project.lapComparison?.comparedLap.lap == 2)
    }

    /// Another session's laps are numbered in the Logbook, which nothing about this file changes.
    @Test func aLapOfAnotherSessionStays() {
        var project = Self.project(lap: nil, .logbook(entryID: UUID(), lap: 3))
        #expect(!project.namesLap(of: Self.file))
        let before = project
        project.carryLaps(of: Self.file, by: Self.onward)
        #expect(project == before)
        #expect(!Project(inputs: project.inputs).namesLap(of: Self.file))
    }
}

/// Runs are set in the video and kept on the session (#934): which of the two is behind.
@Suite("The start and finish of runs, in a video and in the Logbook (#934)")
struct RunAgreementsTests {
    static let line = LapLineSpec(latitude: 10, longitude: 20)
    static let runs = RunLines(start: line, finish: LapLineSpec(latitude: 10.01, longitude: 20))
    static let moved = RunLines(start: line, finish: LapLineSpec(latitude: 10.02, longitude: 20))
    let id = InputID()

    @Test func aVideoJustOpenedTakesTheLogbooks() {
        let agreements = RunAgreements()
        #expect(agreements.step(of: id, video: nil, logbook: Self.runs) == .take)
        #expect(agreements.step(of: id, video: Self.moved, logbook: Self.runs) == .take)
        #expect(agreements.step(of: id, video: Self.runs, logbook: Self.runs) == .none)
        #expect(agreements.step(of: id, video: nil, logbook: nil) == .none)
    }

    @Test func onlyWhatWasChangedInTheVideoSinceGoesToTheLogbook() {
        var agreements = RunAgreements()
        agreements.agree(on: Self.runs, of: id)
        #expect(agreements.step(of: id, video: Self.moved, logbook: Self.runs) == .write)
        #expect(agreements.step(of: id, video: nil, logbook: Self.runs) == .write, "back to laps")
        #expect(agreements.step(of: id, video: Self.runs, logbook: Self.moved) == .take)
        #expect(agreements.step(of: id, video: Self.runs, logbook: nil) == .take)
        // Timed in laps is something to agree on too.
        agreements.agree(on: nil, of: id)
        #expect(agreements.step(of: id, video: Self.runs, logbook: nil) == .write)
        #expect(agreements.step(of: id, video: nil, logbook: Self.runs) == .take)
    }

    @Test func anotherFileInItsPlaceHasAgreedOnNothing() {
        var agreements = RunAgreements()
        agreements.agree(on: nil, of: id)
        agreements.forget(id)
        #expect(agreements.step(of: id, video: Self.runs, logbook: nil) == .take)
    }

    @Test func aFileWithLinesStillToGoToTheLogbookDoesNotTakeThem() {
        let session = UUID()
        var settings = DataInputSettings()
        (settings.logbookEntryID, settings.followsLogbookLaps) = (session, true)
        (settings.lapLine, settings.runFinishLine) = (Self.moved.start, Self.moved.finish)
        let input = Input(id: id, label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
        var project = Project(inputs: [input])
        var entry = VideoLapFollowingTests.entry(nil, runs: Self.runs)
        entry.id = session
        let setup = SessionLapSetup(of: entry, definition: nil)
        #expect(project.followLaps(changedHere: [id]) { _ in setup }.isEmpty)
        #expect(RunLines(project.dataInputs[0].dataSettings ?? settings) == Self.moved)
        #expect(project.followLaps { _ in setup }.map(\.parts).first?.contains(.laps) == true)
        #expect(RunLines(project.dataInputs[0].dataSettings ?? settings) == Self.runs)
    }
}

@Suite("What a video says of having its laps from the Logbook (#934)")
struct LapsFollowingWordingTests {
    typealias Words = LapsFollowingWording

    @Test func itSaysWhatChangedInTheLogbook() {
        let id = InputID()
        #expect(
            Words.followed([LapsRefresh(input: id, parts: [.laps])])
                == "This video followed the Logbook, where what times the laps changed.")
        #expect(
            Words.followed([LapsRefresh(input: id, parts: [.turns]), LapsRefresh(input: id, parts: [.sectors])])
                == "This video followed the Logbook, where the sectors and the turn names changed.")
    }

    @Test func aFileAddedSaysWhatItUsed() throws {
        let line = VideoLapFollowingTests.line
        let plain = try VideoLapFollowingTests.setup(.file(sectors: SectorSpec()))
        #expect(Words.added(at: "Ring", plain) == "Recognised Ring.")
        #expect(Words.added(at: nil, plain) == "The laps are the Logbook's.")
        let whole = try VideoLapFollowingTests.setup(
            .circuit(line, sectors: VideoLapFollowingTests.gates), VideoLapFollowingTests.definition(["1"]))
        #expect(
            Words.added(at: "Ring", whole)
                == "Recognised Ring and used the Logbook's start/finish, sectors, and turn names.")
    }

    @Test func aFileRelinkedToAnotherSaysItStopped() throws {
        #expect(Words.relinked("d", .unchanged, stopsLaps: false) == MappingWording.relinked("d", .unchanged))
        let laps = try #require(Words.relinked("d", .unchanged, stopsLaps: true))
        #expect(laps.contains("no longer has its laps from the Logbook") && !laps.contains("mapping"))
        let both = try #require(Words.relinked("d", .stopped, stopsLaps: true))
        #expect(both.contains("no longer follows the Logbook") && both.contains("the mapping"))
    }
}
