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
        #expect(gone.number(of: 1) == nil && gone.numberOrBest(of: 1) == nil)
    }

    static func lap(_ start: Double, _ end: Double?, _ isComplete: Bool, kind: Lap.Kind = .lap) -> Lap {
        Lap(number: 0, start: start, end: end, isComplete: isComplete, kind: kind)
    }

    /// `laps`, numbered from 0.
    static func parts(_ laps: [Lap]) -> TelemetrySession {
        let laps = laps.enumerated().map { number, lap in
            Lap(number: number, start: lap.start, end: lap.end, isComplete: lap.isComplete, kind: lap.kind)
        }
        return TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [], laps: laps)
    }

    /// The way out of the pits and the way back in are laps with a number too.
    @Test func aWholeLapIsNeverAPartOfOneNow() {
        let old = Self.parts([
            Self.lap(0, 30, false), Self.lap(30, 120, true), Self.lap(120, 210, true), Self.lap(210, nil, false),
        ])
        let new = Self.parts([
            Self.lap(0, 80, false), Self.lap(80, 170, true), Self.lap(170, 255, true), Self.lap(255, nil, false),
        ])
        let carry = LapCarry(from: old, to: new)
        #expect(carry.number(of: 1) == nil && carry.numberOrBest(of: 1) == 2, "its middle is in the way out")
        #expect(carry.number(of: 2) == 1)
        // What was a part of a lap may be one still.
        #expect(carry.number(of: 0) == 0 && carry.number(of: 3) == 2)
        let none = LapCarry(from: old, to: Self.parts([Self.lap(0, nil, false)]))
        #expect(none.numberOrBest(of: 1) == nil && none.number(of: 0) == 0)
    }

    @Test func twoLapsThatAreOneNowAreBothThatOneAndRunsAreCarriedToo() {
        let halves = LapCarry(from: Self.session([0, 45, 90, 180]), to: Self.session([0, 90, 180]))
        #expect([1, 2, 3].map(halves.number(of:)) == [1, 1, 2])
        let runs = LapCarry(
            from: Self.parts([
                Self.lap(0, 40, true, kind: .run), Self.lap(100, 140, true, kind: .run),
                Self.lap(200, 215, false, kind: .run),
            ]),
            to: Self.parts([Self.lap(90, 138, true, kind: .run), Self.lap(190, 215, false, kind: .run)]))
        #expect([0, 1, 2].map(runs.number(of:)) == [nil, 0, 1], "a run that never finished is one still")
    }

    @Test func theLapsOfAnExportAreTheSameOnes() {
        var project = Self.project(lap: nil, .sessionBest)
        #expect(!project.namesLap(of: Self.file))
        project.export.range = .laps(first: 1, last: 3)
        #expect(project.namesLap(of: Self.file) && project.namesLap(of: Self.other), "of either, until they are read")
        project.carryExportedLaps(by: Self.onward)
        #expect(project.export.range == .laps(first: 1, last: 2), "the first is not there any more")
        project.export.range = .laps(first: 1, last: 1)
        project.carryExportedLaps(by: Self.onward)
        #expect(project.export.range == .whole)
        project.export.range = .laps(first: 1, last: 3)
        project.carryExportedLaps(by: nil)
        #expect(project.export.range == .whole, "another file's laps now")
        project.export.range = .span(start: 1, end: 3)
        project.carryExportedLaps(by: Self.onward)
        #expect(project.export.range == .span(start: 1, end: 3))
    }

    /// A number that stands for nothing would stand for another lap once there is one.
    @Test func withNoWholeLapLeftNothingIsNamed() {
        let gone = LapCarry(from: Self.session([0, 90, 180]), to: Self.parts([Self.lap(0, nil, false)]))
        var project = Self.project(lap: 1, .otherInput(dataInputID: Self.other, lap: 1), comparing: (1, 1))
        project.carryLaps(of: Self.other, by: gone)
        #expect(project.coaching?.reference == .sessionBest && project.lapComparison == nil)
        #expect(project.coaching?.lap == 1, "of the file that is as it was")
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

@Suite("What a video says of having its laps from the Logbook (#934)")
struct LapsFollowingWordingTests {
    typealias Words = LapsFollowingWording

    @Test func itSaysWhatChangedInTheLogbook() {
        let id = InputID()
        #expect(
            Words.followed([LapsRefresh(input: id, parts: [.laps])])
                == "This video followed the Logbook, where the lap timing changed.")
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
