/// How tall the editor timeline's data lanes are, and when they scroll (#868).
///
/// Every data file has a lane of its own, in the project's order of data inputs. Two files used to
/// share one lane, their names and lap marks drawn over each other. The timeline grows by a lane
/// for each file up to `visibleLimit`; past that, or when the window is too short to give the
/// preview its least height as well, the lanes keep their height and scroll in the room they have
/// rather than being squeezed. One file is one lane, exactly as tall as the single lane was.
///
/// Arithmetic only, here so that it can be tested: nothing about it is stored in the project.
public struct TimelineDataLanes: Equatable, Sendable {
    /// One lane, without the divider under it.
    public static let laneHeight: Double = 22
    /// The divider under each lane.
    public static let dividerHeight: Double = 1
    /// The most lanes the timeline grows to show at once; any more scroll.
    public static let visibleLimit = 3

    /// How many data files the project has.
    public let fileCount: Int

    public init(count: Int) {
        fileCount = max(0, count)
    }

    /// A lane and its divider.
    public static var pitch: Double { laneHeight + dividerHeight }

    /// Every lane with its divider: how tall they are when none is hidden.
    public var contentHeight: Double { Double(fileCount) * Self.pitch }

    /// The room the timeline asks for: a lane for each file, up to the limit.
    public var idealHeight: Double { Double(min(fileCount, Self.visibleLimit)) * Self.pitch }

    /// The least room the lanes are given: one lane, or none without a data file. What the window
    /// needs at its smallest is therefore what it needed with one shared lane.
    public var minimumHeight: Double { fileCount == 0 ? 0 : Self.pitch }

    /// The room the lanes take when the timeline can spare `available` points for them.
    public func height(offered available: Double) -> Double {
        min(max(available, minimumHeight), idealHeight)
    }

    /// The part of a file from `start` to `end`, in the video's time, that a timeline `duration` long has room for, which
    /// is what its bar covers; `nil` for a file none of which falls there, whose lane is empty. A log that outlasts the
    /// video is cut off where the timeline ends rather than drawn to its own end: a bar wider than the lane was centred
    /// in it, its laps and the playhead minutes off the ruler (#463).
    public static func shown(from start: Double, to end: Double, in duration: Double) -> (start: Double, end: Double)? {
        let shown = (start: max(start, 0), end: min(end, duration))
        return shown.end > shown.start ? shown : nil
    }

    /// Whether some lane is out of sight in `height` points, so that the lanes must scroll.
    public func scrolls(in height: Double) -> Bool {
        contentHeight > height + 0.5
    }
}
