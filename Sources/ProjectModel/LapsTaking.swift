import Foundation

/// A data file with laps of its own that takes its session's from the Logbook, as the driver asked (#934): one of a
/// video saved before a file could follow them, or relinked to its session's file again.
extension Project {
    /// Whether that is offered for `id`. `session` is what the Logbook has of the session the file is, and `setup` what
    /// that is timed, split and named by, `nil` where its circuit's definition cannot be read. `isItsFile` says that the
    /// file is that session's by its bytes: another app's export counts laps in its own way, and one relinked to
    /// another drive is still said to be the session.
    public func canTakeLaps(
        of id: InputID, from session: LogbookEntry?, setup: SessionLapSetup?, isItsFile: Bool
    ) -> Bool {
        // One that follows has nothing to take, whether or not anything times its session yet.
        guard let settings = input(id)?.dataSettings, !settings.followsLogbookLaps, let session else { return false }
        return settings.logbookEntryID == session.id && session.saysWhatTimesIt && isItsFile && setup != nil
    }

    /// Has the file `id` follow the Logbook's laps from here on, beginning with `setup`.
    ///
    /// What an earlier build read of a file's laps and corners in its own way is read as the Logbook reads it: with
    /// those flags left on, the file would have other laps or turns than the session it says it follows. The flags that
    /// are about anything else stay, and so does all that they keep.
    public mutating func useLogbookLaps(_ id: InputID, setup: SessionLapSetup) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].changeDataSettings {
            $0.followsLogbookLaps = true
            $0.takeLaps(setup)
            ($0.legacyFirstLap, $0.legacyFirstRecordingOnly, $0.legacyLapsAcrossStops) = (false, false, false)
            ($0.legacyCornersPerLap, $0.legacyCornersOnlyDropped) = (false, false)
        }
    }
}

/// What Use the Logbook's Laps and Sectors… asks about before it does it (#934): all that the video would show
/// otherwise, by reading its file both ways. Nothing is in it that stays the same.
public struct LapsQuestion: Hashable, Sendable {
    public struct Change<Value: Hashable & Sendable>: Hashable, Sendable {
        public var was: Value
        public var now: Value

        public init(was: Value, now: Value) { (self.was, self.now) = (was, now) }
    }

    /// The whole laps, or runs, and how the others differ where those are the same.
    public struct Laps: Hashable, Sendable {
        public var timed: TimedLaps
        public var areRuns: Bool

        public init(_ timed: TimedLaps, areRuns: Bool = false) { (self.timed, self.areRuns) = (timed, areRuns) }
    }

    /// Of laps that are as many as before, with the same best.
    public enum Same: Hashable, Sendable {
        /// Whole laps with other numbers.
        case renumbered
        /// The whole ones are the same: what is before, between or after them is not.
        case besidesWholeOnes
        case otherMoments
    }

    /// A lap the video names by its number.
    public struct NamedLap: Hashable, Sendable {
        public var use: LapUse
        public var was: Int
        /// `nil` for one that is not there any more.
        public var now: Int?
        /// Whether a best lap takes the place of one that is not there.
        public var hasBest: Bool

        public init(use: LapUse, was: Int, now: Int?, hasBest: Bool = true) {
            (self.use, self.was, self.now, self.hasBest) = (use, was, now, hasBest)
        }
    }

    public enum LapUse: Hashable, Sendable {
        case coached
        /// Coaching's reference: a lap of the file for itself, or for another file.
        case reference
        case compared
    }

    /// The corners the map numbers.
    public struct Turns: Hashable, Sendable {
        public var count: Change<Int>
        /// Names the video has for its turns that go, and names of the circuit that come.
        public var namesGone = 0
        public var namesTaken = 0
        /// Corners found where there was none.
        public var elsewhere = 0
        /// Whether the names that go can be given to the circuit first.
        public var canBeSaved = false

        public init(count: Change<Int>, namesGone: Int = 0, namesTaken: Int = 0, elsewhere: Int = 0) {
            (self.count, self.namesGone, self.namesTaken, self.elsewhere) = (count, namesGone, namesTaken, elsewhere)
        }
    }

    public enum Edges: Hashable, Sendable { case taken, replaced, gone }

    /// The start and the finish that the video has for its runs.
    public enum RunLinesSetHere: Hashable, Sendable { case replaced, gone }

    /// A lap of another session that the video is read against.
    public struct OtherLap: Hashable, Sendable {
        public var number: Int?
        public var seconds: Double?

        public init(number: Int? = nil, seconds: Double?) { (self.number, self.seconds) = (number, seconds) }
    }

    public var laps: Change<Laps>?
    public var same: Same?
    /// What times the session: `nil` for runs.
    public var timing: SessionTiming.Source?
    public var runLines: RunLinesSetHere?
    public var named: [NamedLap] = []
    /// `now` is `nil` where none of them is left.
    public var exported: Change<ClosedRange<Int>?>?
    /// What was recorded after a pause is read too.
    public var readsOn = false
    /// The same twice where the sectors end at other places.
    public var sectors: Change<SectorSpec>?
    /// What each is called, `nil` for none.
    public var circuit: Change<String?>?
    public var turns: Turns?
    public var edges: Edges?
    /// The lap Coaching reads the file against, of `referenceSession`.
    public var reference: Change<OtherLap?>?
    public var referenceSession = ""
    public var personalBest: Change<OtherLap?>?

    public init() {}

    /// Whether the video reads the same either way, and need not be asked about.
    public var isEmpty: Bool {
        laps == nil && runLines == nil && named.isEmpty && exported == nil && !readsOn && sectors == nil
            && circuit == nil && turns == nil
            && edges == nil && reference == nil && personalBest == nil
    }
}
