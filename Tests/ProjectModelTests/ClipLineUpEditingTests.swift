import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

@Suite("Lining a clip up in the Logbook (#929)")
struct ClipLineUpEditingTests {
    typealias Fixture = ClipPlacementTests

    // MARK: - The steps

    @Test func aStepIsASecondATenthOrOneFrameOfTheClip() {
        #expect(LineUpStep.second.seconds(.later, frameRate: nil) == 1)
        #expect(LineUpStep.second.seconds(.earlier, frameRate: 25) == -1)
        #expect(LineUpStep.tenth.seconds(.earlier, frameRate: nil) == -0.1)
        // The clip's own rate, whatever a video made from it runs at.
        #expect(LineUpStep.frame.seconds(.later, frameRate: 50) == 0.02)
        #expect(LineUpStep.frame.seconds(.earlier, frameRate: 25) == -0.04)
        for unknown in [nil, 0, .nan] as [Double?] {
            #expect(LineUpStep.frame.seconds(.later, frameRate: unknown) == nil)
        }
    }

    @Test func everyStepsNameTellsItFromTheOthers() {
        let names = LineUpStep.Direction.allCases.flatMap { way in LineUpStep.allCases.map { $0.label(way) } }
        #expect(Set(names).count == 6)
        #expect(names.contains("Move Clip 1 Second Later") && names.contains("Move Clip a Tenth of a Second Earlier"))
    }

    /// What each step leaves in the day's file, from where the camera's clock had the clip.
    @Test func eachStepWritesALineUpByHandFromWhereTheClipIs() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "line-up-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try logbook.save(Fixture.entry())
        var day = TrackDay(date: Date(timeIntervalSince1970: Fixture.began))
        let clip = Fixture.clip(at: 100)
        day.clips = [clip]
        try logbook.saveDay(day)
        var expected = 100.0
        for way in LineUpStep.Direction.allCases {
            for step in LineUpStep.allCases {
                let seconds = try #require(step.seconds(way, frameRate: 25))
                #expect(try logbook.nudgeLineUp(ofClip: clip.id, by: seconds, in: Fixture.session))
                expected += seconds
                let kept = try #require(logbook.day(id: day.id)?.clips.first?.lineUp)
                #expect(abs(kept.sessionTime - expected) < 1e-9 && kept.origin == .byHand, "\(way) \(step)")
            }
        }
    }

    @Test func aClipNothingPlacesStartsWithItsSessionAndIsMovedFromThere() throws {
        var lost = Fixture.clip(at: nil, by: .byHand)
        #expect(lost.startSummary(in: Fixture.session) == nil && lost.span(in: Fixture.session) == nil)
        let start = try #require(ClipRecord.startOfSession(Fixture.session))
        lost.lineUpByHand(at: start)
        #expect(lost.startSummary(in: Fixture.session) == "Starts 0:00.000 into the session")
        #expect(lost.span(in: Fixture.session) == 0...300)
        // A session timed since 1970 starts at its own first moment, not at nought.
        let epoch = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [1e9, 1e9 + 60], values: [1, 2])
            ])
        lost.lineUpByHand(at: try #require(ClipRecord.startOfSession(epoch)) + 61.25)
        #expect(lost.startSummary(in: epoch) == "Starts 1:01.250 into the session")
        lost.lineUpByHand(at: 1e9 - 2.5)
        #expect(lost.startSummary(in: epoch) == "Starts 0:02.500 before the session")
    }

    // MARK: - The words

    @Test func aClipSetByHandSaysWhatClearingGoesBackTo() {
        func summary(_ clip: ClipRecord) -> String { clip.lineUpSummary(in: Fixture.entry(), Fixture.session) }
        var clip = Fixture.clip(at: 100)
        #expect(summary(clip) == "Lined up by the camera's clock (GoPro GPS clock).")
        #expect(clip.placementOnceCleared(in: Fixture.entry(), Fixture.session) == nil)
        clip.lineUpByHand(at: 99)
        #expect(summary(clip) == "Lined up by hand. Clear Line-Up goes back to the camera's clock.")
        #expect(clip.placement(in: Fixture.entry()).sentence == "Lined up by hand")
        clip.clearLineUpByHand()
        #expect(clip.startSummary(in: Fixture.session) == "Starts 1:40.000 into the session")

        var dated = Fixture.clip(at: 100)
        dated.clock = ClipRecord.Placement.fileDate
        dated.lineUpByHand(at: 99)
        #expect(summary(dated).hasSuffix("Clear Line-Up goes back to the file's date."))

        var given = Fixture.clip(at: nil, by: .byHand)
        #expect(summary(given) == "Not lined up with it yet.")
        given.lineUpByHand(at: 99)
        #expect(summary(given).hasSuffix("Clear Line-Up matches its sound and movement again."))

        var lost = Fixture.clip(at: nil, by: .clock)
        lost.lineUpByHand(at: 99)
        #expect(summary(lost).hasSuffix("Without it, nothing lines the clip up."))
    }

    // MARK: - The laps shown

    static let laps = [
        Lap(number: 1, start: 0, end: 50, isComplete: true), Lap(number: 2, start: 50, end: 90, isComplete: true),
        Lap(number: 3, start: 90, end: 132, isComplete: true), Lap(number: 4, start: 132, end: 170, isComplete: true),
    ]

    @Test func liningUpOpensOnLapsTheClipShows() {
        // The quickest two, 4 and 2; the clip filmed one of them whole: as the view opens.
        #expect(LineUpLaps.opening(Self.laps, chosen: [4, 2], clip: 40...100) == [4, 2])
        // It filmed neither whole, and two others.
        #expect(LineUpLaps.opening(Self.laps, chosen: [4, 2], clip: -5...60) == [1])
        #expect(LineUpLaps.opening(Self.laps, chosen: [1], clip: 45...140) == [2, 3])
        // No lap whole: the one it shows most of.
        #expect(LineUpLaps.opening(Self.laps, chosen: [4, 2], clip: 80...120) == [3])
        // No lap at all.
        #expect(LineUpLaps.opening(Self.laps, chosen: [4, 2], clip: 300...400) == [4, 2])
        // The lap being driven when the log ended has no end, and no trace to show.
        let open = [Lap(number: 1, start: 0, end: nil, isComplete: false)]
        #expect(LineUpLaps.opening(open, chosen: [], clip: 0...10).isEmpty)
    }

    @Test func theLapsStayWhileTheClipIsMovedAcrossThem() {
        // Lap 2 whole at first; moved, the clip shows only its end, and lap 3 whole.
        #expect(LineUpLaps.moved(Self.laps, chosen: [2], from: 49...111, to: 88...150) == [2])
        // Moved off it altogether.
        #expect(LineUpLaps.moved(Self.laps, chosen: [2], from: 88...177, to: 91...180) == [4])
        // From before the session, where it showed no lap, onto one.
        #expect(LineUpLaps.moved(Self.laps, chosen: [4, 2], from: -60...(-1), to: -5...54) == [1])
    }

    @Test func lapsTheDriverTicksAreLeftWhenTheClipMoves() {
        // Lap 4 ticked while the clip shows lap 1, to move it there: a step on the way keeps it.
        #expect(LineUpLaps.moved(Self.laps, chosen: [4], from: 0...50, to: 1...51) == [4])
        #expect(LineUpLaps.moved(Self.laps, chosen: [4], from: 81...131, to: 82...132.5) == [4])
        // None of the session's laps ticked: none is ticked for them.
        #expect(LineUpLaps.moved(Self.laps, chosen: [], from: 0...50, to: 91...180).isEmpty)
        #expect(LineUpLaps.moved(Self.laps, chosen: [], from: 300...350, to: 0...50).isEmpty)
    }

    @Test func anotherSessionsLapsStayWhenTheClipsLapsChange() {
        let home: Set = ["a#1", "a#2", "a#3"]
        func laps(_ laps: [String], in chosen: [String]) -> [String] {
            LineUpLaps.replacing(home, with: laps, in: chosen, limit: 4)
        }
        #expect(laps(["a#3"], in: ["a#1", "a#2"]) == ["a#3"])
        #expect(laps(["a#3"], in: ["a#1", "b#7"]) == ["a#3", "b#7"])
        #expect(laps(["a#3"], in: ["b#7", "a#1"]) == ["b#7", "a#3"], "the reference stays the reference")
        #expect(laps(["a#3"], in: ["b#7"]) == ["b#7", "a#3"])
        #expect(laps(["a#2", "a#3"], in: ["a#1", "b#7", "b#8", "b#9"]) == ["a#2", "a#3", "b#7", "b#8"])
        #expect(laps([], in: ["a#1", "b#7"]) == ["b#7"])
    }

    @Test func aClipOfUnknownLengthHasItsFiles() {
        var clip = Fixture.clip(at: 100)
        let known = clip.span(in: Fixture.session)
        #expect(known != nil && clip.span(in: Fixture.session, fileLength: 7) == known, "the Logbook's own comes first")
        clip.durationSeconds = nil
        #expect(clip.span(in: Fixture.session) == nil)
        #expect(clip.span(in: Fixture.session, fileLength: 0) == nil)
        #expect(clip.span(in: Fixture.session, fileLength: 7) == known.map { $0.lowerBound...($0.lowerBound + 7) })
    }

    @Test func thePictureOpensWhereTheClipShowsTheLap() {
        #expect(LineUpLaps.firstPlace(on: 50...90, clip: 0...100) == 50, "the start line")
        #expect(LineUpLaps.firstPlace(on: 50...90, clip: 70...100) == 80)
        #expect(LineUpLaps.firstPlace(on: 50...90, clip: 90...100) == nil)
    }

    // MARK: - The checklist

    @Test func theChecklistAsksForClipsNothingLinesUp() {
        let entry = Fixture.entry()
        func checklist(_ clips: [ClipRecord]) -> LogbookChecklist {
            var day = TrackDay(date: Date(timeIntervalSince1970: Fixture.began))
            day.clips = clips
            return LogbookChecklist(entries: [entry], days: [day], coached: false, sawProgress: false)
        }
        #expect(checklist([]).clipsLinedUp, "a logger alone has nothing to line up")
        #expect(checklist([Fixture.clip(at: 100)]).clipsLinedUp)
        var lost = Fixture.clip(at: nil, by: .byHand)
        #expect(!checklist([Fixture.clip(at: 100), lost]).clipsLinedUp)
        var day = TrackDay(date: Date(timeIntervalSince1970: Fixture.began))
        day.clips = [Fixture.clip(at: 100), lost]
        #expect(LogbookChecklist.sessionToLineUp(in: [entry], days: [day])?.clip.id == lost.id)
        lost.lineUpByHand(at: 3)
        #expect(checklist([lost]).clipsLinedUp)
        // One given to no session waits on the day, not here.
        lost.assign(toSession: nil)
        #expect(checklist([lost]).clipsLinedUp)
        #expect(!LogbookChecklist(entries: [], days: [], coached: false, sawProgress: false).clipsLinedUp)
    }
}
