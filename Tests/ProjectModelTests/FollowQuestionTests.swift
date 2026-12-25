import Foundation
import Testing

@testable import ProjectModel

/// Whether the driver is asked before a video follows the Logbook (#930): always, when it would move.
@Suite("The question before following the Logbook (#930)")
struct FollowQuestionTests {
    static let session = SeatingTests.session
    static let front = SeatingTests.front
    static let rear = SeatingTests.rear
    static let lineUps = SeatingTests.lineUps
    /// The data runs from 0 to 600 of its own seconds.
    static let range = 0.0...600

    /// A video with a line-up of its own, and the links the Logbook would give its clips.
    static func own(_ project: Project) -> (project: Project, links: [InputID: LogbookClipLink]) {
        var own = project
        own.stopFollowing(session)
        let links = project.videoInputs.compactMap { clip in clip.logbookClip.map { (clip.id, $0) } }
        return (own, Dictionary(links) { first, _ in first })
    }

    static func question(
        _ project: Project, lineUps: [UUID: Double] = lineUps, range: ClosedRange<Double>? = range,
        lengths: [InputID: Double]? = nil
    ) -> FollowQuestion? {
        let (own, links) = own(project)
        return own.questionToFollow(
            session, links: links, lineUps: lineUps, range: range,
            lengths: lengths ?? SessionLayoutTests.lengths(project))
    }

    @Test func inStepWithTheLogbookThereIsNothingToAsk() {
        #expect(Self.question(SeatingTests.seated()) == nil)
        var close = SeatingTests.seated()
        close.inputs[1].sync.offsetInProject += 0.01
        #expect(Self.question(close) == nil, "under half a frame")
    }

    @Test func anotherLineUpIsAskedAboutAndCanBeKept() throws {
        var project = SeatingTests.seated()
        project.inputs[2].sync.startPositionInInput += 3
        let question = try #require(Self.question(project))
        #expect(question.moves == [.init(clip: "front", seconds: 3), .init(clip: "rear", seconds: 3)])
        #expect(question.own == [Self.front: 103, Self.rear: 110.5])
        // Only the clip that differs is written; the other stays placed as the Logbook has it.
        project = SeatingTests.seated()
        project.inputs[1].sync.offsetInProject += 2
        #expect(Self.question(project)?.own == [Self.rear: 109.5])
    }

    /// One recording split, its second part slid earlier: only the first part is where the Logbook has it.
    @Test func aPartOfASplitClipThatWasMovedIsAskedAbout() throws {
        var second = SeatingTests.clip(Self.front, "front 2", trim: TrimRange(start: 30, end: nil))
        second.sync.offsetInProject = 20
        var project = SeatingTests.seated()
        project.inputs.append(second)
        let question = try #require(Self.question(project))
        #expect(question.moves.map(\.clip) == ["front 2"])
        #expect(abs((question.moves.first?.seconds ?? 0) + 10) < 1e-9)
        #expect(question.own.isEmpty, "the Logbook has one place for the recording")
        #expect(FollowingWording.words(question, canKeep: false).contains("this video has more than one"))
        // Following, the part that moved is said, and the parts that moved alike are said once.
        let changes = project.follow(Self.session, lineUps: Self.lineUps)
        #expect(FollowingWording.moves(changes, in: project).map(\.clip) == ["front 2"])
        let later = project.follow(Self.session, lineUps: [Self.front: 101, Self.rear: 107.5])
        #expect(later.count == 2 && FollowingWording.moves(later, in: project).map(\.clip) == ["front"])
    }

    /// A cool-down lap filmed after the log ended, or a clip whose length is not known, does not make the
    /// line-up of the others nothing.
    @Test func aClipOutsideTheSessionDoesNotAnswerForTheRest() throws {
        let cool = UUID()
        var project = Project(inputs: [
            SeatingTests.clip(Self.front, "front"), SeatingTests.clip(cool, "cool"), SeatingTests.data(),
        ])
        project.follow(Self.session, lineUps: [Self.front: 100, cool: 640])
        project.inputs[2].sync.startPositionInInput += 5
        for lengths in [SessionLayoutTests.lengths(project), [:]] {
            let question = try #require(
                Self.question(project, lineUps: [Self.front: 100, cool: 640], lengths: lengths))
            #expect(question.moves.count == 2 && question.own == [Self.front: 105, cool: 645])
        }
    }

    @Test func clipsWithoutTheirDataAreAskedAboutWhenTheyMoveAgainstEachOther() throws {
        var project = SeatingTests.seated()
        project.inputs.removeLast()
        #expect(Self.question(project, range: nil) == nil)
        project.inputs[1].sync.offsetInProject += 4
        let question = try #require(Self.question(project, range: nil))
        #expect(question.moves == [.init(clip: "rear", seconds: 4)])
        #expect(question.own == [Self.rear: 111.5], "beside the front clip, where the Logbook has that")
    }

    /// Data in seconds counted from 1970 that was never lined up plays nothing: there is no line-up to lose.
    @Test func dataThatPlaysNothingIsNotAskedAbout() {
        let start = 1_700_000_000.0
        let project = Project(inputs: [SeatingTests.clip(Self.front, "front"), SeatingTests.data()])
        #expect(Self.question(project, lineUps: [Self.front: start + 90], range: start...(start + 600)) == nil)
        // Counted from 0 it does play, whether anyone put it there or not.
        #expect(Self.question(project) != nil)
        // Beside a camera of its own that it is lined up with, following would take it away from that.
        var other = SeatingTests.clip(Self.rear, "other", SyncSettings(offsetInProject: 100))
        other.logbookClip = nil
        var beside = Project(inputs: [
            SeatingTests.clip(Self.front, "front"), other,
            SeatingTests.data("log", SyncSettings(startPositionInInput: start, offsetInProject: 100)),
        ])
        #expect(
            Self.question(beside, lineUps: [Self.front: start + 90], range: start...(start + 600))?.staying == ["other"]
        )
        beside.inputs.remove(at: 1)
        #expect(Self.question(beside, lineUps: [Self.front: start + 90], range: start...(start + 600)) == nil)
    }

    @Test func aLineUpTheLogbookLacksIsOfferedToIt() throws {
        let question = try #require(Self.question(SeatingTests.seated(), lineUps: [Self.front: 100]))
        #expect(question.moves.isEmpty && question.notLinedUp == ["rear"])
        #expect(question.own == [Self.rear: 107.5])
        #expect(FollowingWording.words(question, canKeep: true).contains("has not lined “rear” up"))
    }
}

/// What a window remembers of clips just added (#930).
@Suite("Clips just added and the Logbook (#930)")
struct FollowingRecordsTests {
    static let link = LogbookClipLink(clipID: SeatingTests.front, sessionID: SeatingTests.session)

    static func added() -> Project {
        var clip = SeatingTests.clip(SeatingTests.front, "front")
        clip.logbookClip = nil
        return Project(inputs: [clip, SeatingTests.data()])
    }

    @Test func arrivingEndsWhenTheVideoIsSaved() {
        let ids = [InputID(), InputID()]
        var arrivals = ClipArrivals()
        arrivals.add(ids, saves: 2)
        #expect(arrivals.clips(saves: 2) == Set(ids))
        #expect(arrivals.clips(saves: 3).isEmpty)
        arrivals.remove([ids[0]])
        #expect(arrivals.clips(saves: 2) == [ids[1]])
    }

    /// Added, a gauge moved, entered in the Logbook, then Undo of the gauge: the clip still follows.
    @Test func undoOfAnotherStepLeavesTheClipFollowing() {
        let beforeGauge = Self.added()
        let clip = beforeGauge.inputs[0].id
        var records = ClipEnrolments()
        #expect(records.restoring(beforeGauge, from: 1).project == beforeGauge, "nothing entered yet")
        records.record([clip: Self.link], in: beforeGauge, at: 2)
        let undone = records.restoring(beforeGauge, from: 1)
        #expect(undone.project.inputs[0].logbookClip == Self.link && undone.relinked == [clip])
        // A step kept after it says how it was: following stopped, and Undo went back to that.
        #expect(records.restoring(beforeGauge, from: 3).relinked.isEmpty)
        // Before it was added there is no clip, and with another file it is not the one entered.
        #expect(records.restoring(Project(), from: 0).project == Project())
        var other = beforeGauge
        other.inputs[0].source = MediaReference(path: "other.mp4")
        #expect(records.restoring(other, from: 1).project == other)
    }

    /// The same for a data file (#933): what it is, and that it follows the session's mapping.
    @Test func undoOfAnotherStepLeavesTheDataFollowing() throws {
        var plain = Self.added()
        plain.inputs[1].changeDataSettings { $0.logbookEntryID = nil }
        let data = plain.inputs[1].id
        let table = AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "mph")])
        var records = DataEnrolments()
        records.record(.init(entryID: SeatingTests.session, mapping: table), of: data, in: plain, at: 2)
        let undone = try #require(records.restoring(plain, from: 1).inputs[1].dataSettings)
        #expect(undone.logbookEntryID == SeatingTests.session && undone.logbookMapping == table)
        #expect(records.restoring(plain, from: 3) == plain)
        #expect(records.restoring(Project(), from: 0) == Project())
        var other = plain
        other.inputs[1].source = MediaReference(path: "other.csv")
        #expect(records.restoring(other, from: 1) == other)
        // One it has had since is what it has.
        var linked = plain
        linked.inputs[1].changeDataSettings { $0.logbookEntryID = UUID() }
        #expect(records.restoring(linked, from: 1) == linked)
        // Mapped by the driver before it was entered, it keeps that.
        plain.inputs[1].changeDataSettings { $0.attributeMappings = table }
        let mapped = try #require(records.restoring(plain, from: 1).inputs[1].dataSettings)
        #expect(mapped.logbookEntryID == SeatingTests.session && mapped.logbookMapping == nil)
    }

    @Test func onlyTheDriversOwnLineUpCountsAsTheirs() {
        var project = Self.added()
        let data = project.inputs[1].id
        var byHand = HandLineUps()
        #expect(!byHand.moved(SeatingTests.session, in: project))
        byHand.watch(project)
        let clocks = SyncSettings(startPositionInInput: 90)
        project.inputs[1].sync = clocks
        byHand.appPlaced(data, at: clocks)
        #expect(!byHand.moved(SeatingTests.session, in: project), "the clocks did that")
        project.inputs[1].sync.startPositionInInput += 0.1
        // Another file added meanwhile does not make the nudge the starting point.
        byHand.watch(project)
        #expect(byHand.moved(SeatingTests.session, in: project))
        #expect(!byHand.moved(UUID(), in: project))
    }
}
