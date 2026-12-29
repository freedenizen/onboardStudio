import ProjectModel
import Testing

/// #868: a lane per data file, the timeline growing to a limit and scrolling past it.
@Suite struct TimelineDataLanesTests {
    private let pitch = TimelineDataLanes.laneHeight + TimelineDataLanes.dividerHeight

    @Test func noDataFileTakesNoRoom() {
        let lanes = TimelineDataLanes(count: 0)
        #expect(lanes.minimumHeight == 0)
        #expect(lanes.idealHeight == 0)
        #expect(lanes.height(offered: 500) == 0)
        #expect(!lanes.scrolls(in: 0))
    }

    /// One file is the one lane it always was, 22 points and a divider, whatever room is offered.
    @Test func oneDataFileIsTheLaneItAlwaysWas() {
        let lanes = TimelineDataLanes(count: 1)
        #expect(TimelineDataLanes.laneHeight == 22)
        #expect(lanes.minimumHeight == 23)
        #expect(lanes.idealHeight == 23)
        #expect(lanes.height(offered: 0) == 23)
        #expect(lanes.height(offered: 500) == 23)
        #expect(!lanes.scrolls(in: 23))
    }

    /// Each file up to the limit adds a lane to what the timeline asks for, and with the room for
    /// them none scrolls.
    @Test func eachFileUpToTheLimitAddsALane() {
        for count in 2...TimelineDataLanes.visibleLimit {
            let lanes = TimelineDataLanes(count: count)
            #expect(lanes.idealHeight == Double(count) * pitch)
            #expect(lanes.height(offered: 1_000) == lanes.idealHeight)
            #expect(!lanes.scrolls(in: lanes.idealHeight))
        }
    }

    /// Past the limit the timeline stops growing and the lanes scroll.
    @Test func pastTheLimitTheLanesScroll() {
        let lanes = TimelineDataLanes(count: TimelineDataLanes.visibleLimit + 2)
        #expect(lanes.idealHeight == Double(TimelineDataLanes.visibleLimit) * pitch)
        #expect(lanes.contentHeight == Double(TimelineDataLanes.visibleLimit + 2) * pitch)
        #expect(lanes.height(offered: 1_000) == lanes.idealHeight)
        #expect(lanes.scrolls(in: lanes.height(offered: 1_000)))
    }

    /// A window too short for every lane and the preview's minimum gives the lanes what it can
    /// spare, never less than one lane, and they scroll; the window's least height is what it was
    /// with one shared lane.
    @Test func aShortWindowKeepsOneLaneAndScrolls() {
        let lanes = TimelineDataLanes(count: 2)
        #expect(lanes.minimumHeight == pitch)
        #expect(lanes.height(offered: 0) == pitch)
        #expect(lanes.height(offered: -40) == pitch)
        #expect(lanes.height(offered: 30) == 30)
        #expect(lanes.scrolls(in: lanes.height(offered: 30)))
        #expect(!lanes.scrolls(in: lanes.height(offered: 2 * pitch)))
    }

    @Test func aNegativeCountIsNone() {
        #expect(TimelineDataLanes(count: -1) == TimelineDataLanes(count: 0))
    }

    @Test func aBarCoversWhatOfTheFileFallsInTheVideo() throws {
        let whole = try #require(TimelineDataLanes.shown(from: 1, to: 2, in: 3))
        #expect(whole == (1, 2))
        let cut = try #require(TimelineDataLanes.shown(from: -12.5, to: 100, in: 3))
        #expect(cut == (0, 3))
        #expect(TimelineDataLanes.shown(from: 17.5, to: 100, in: 3) == nil)
        #expect(TimelineDataLanes.shown(from: -20, to: -1, in: 3) == nil)
    }
}
