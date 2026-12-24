import Foundation
import TelemetryKit

/// How far a driver has come along the Logbook's Getting Started (#452): from a day's files to a
/// video, a coaching session and the progress across visits — read from the logbook where it
/// keeps a trace, and from what the window remembers where it keeps none.
public struct LogbookChecklist: Sendable, Equatable {
    /// There is a session in the logbook.
    public let hasSessions: Bool
    /// Every session names its car.
    public let carsNamed: Bool
    /// Every clip that goes with a session is lined up with it (#929). True of sessions with no
    /// clips, which have nothing left to line up, as a logger alone gives.
    public let clipsLinedUp: Bool
    /// A saved project has been made from a session, or a video exported from one (#667): the
    /// export is the video, whether or not its project was ever saved.
    public let madeVideo: Bool
    /// The Coaching window has been opened on a session — from the Logbook, or from a project that
    /// reads a session's data file (#864) — or a session has coaching choices.
    public let coached: Bool
    /// Trends or the Season has been looked at.
    public let sawProgress: Bool

    public init(entries: [LogbookEntry], days: [TrackDay] = [], coached: Bool, sawProgress: Bool) {
        hasSessions = !entries.isEmpty
        clipsLinedUp = hasSessions && Self.sessionToLineUp(in: entries, days: days) == nil
        carsNamed = hasSessions && !entries.contains { $0.car.trimmingCharacters(in: .whitespaces).isEmpty }
        madeVideo = entries.contains { !$0.projects.isEmpty || !$0.exports.isEmpty }
        self.coached = coached || entries.contains { $0.coaching != nil }
        self.sawProgress = sawProgress
    }

    public var isComplete: Bool {
        hasSessions && carsNamed && clipsLinedUp && madeVideo && coached && sawProgress
    }

    /// The newest session with a clip that nothing lines up with it yet, and that clip (#929).
    public static func sessionToLineUp(in entries: [LogbookEntry], days: [TrackDay]) -> (
        entry: LogbookEntry, clip: ClipRecord
    )? {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let waiting = days.flatMap(\.clips).compactMap { clip -> (entry: LogbookEntry, clip: ClipRecord)? in
            guard let entry = clip.sessionID.flatMap({ byID[$0] }), clip.placement(in: entry) == .notLinedUp else {
                return nil
            }
            return (entry, clip)
        }
        return waiting.max { $0.entry.when < $1.entry.when }
    }

    /// Coaching has been opened on a session's laps: the Getting Started step it ticks leaves no
    /// trace in the logbook, so the preference remembers it. The Logbook's **Coach…** notes it as
    /// it opens the window; **Video ▸ Coaching…** notes it the same way when the project has a
    /// data file for Coaching to read (#864) — its plan is kept in the project, not on a session,
    /// so the step stayed open after a whole walk from a project. `input` is the data file Coaching
    /// reads, `nil` when the project has none. `hasCompleteLap` is false when its session has been
    /// read and has no complete lap: Coaching has nothing to coach there, and the step stays (#891).
    public static func noteCoaching(
        reading input: Input?, hasCompleteLap: Bool = true, in defaults: UserDefaults = .standard
    ) {
        guard input?.dataSettings != nil, hasCompleteLap else { return }
        defaults.set(true, for: Preferences.logbookCoached)
    }

    /// The newest session with a complete lap (#891): what Getting Started's buttons choose and
    /// coach. The newest of all was often the camera's own recording, made with no logger running,
    /// which has no laps to make a video of or to coach. Of those, the newest whose GPS can carry
    /// corner-level advice, rated against `gps` (Settings ▸ GPS), when there is one (#908): the
    /// newest was sometimes the one session the Logbook rated poor, and Coaching went through it
    /// corner by corner. With none fit, the newest with a complete lap.
    public static func newestSessionWithLaps(
        in entries: [LogbookEntry], gps options: GPSQuality.Options = .init()
    ) -> LogbookEntry? {
        let withLaps = entries.filter(coachingCounts(on:))
        let fit = withLaps.filter { $0.gpsCarriesCornerAdvice(options) }
        return (fit.isEmpty ? withLaps : fit).max { $0.when < $1.when }
    }

    /// Whether Coaching opened on `entry` ticks *Be coached through a lap* (#891): only on a session
    /// with a complete lap, where it has a lap to coach. On one without, it says *No Complete Laps*.
    public static func coachingCounts(on entry: LogbookEntry) -> Bool { entry.completeLapCount > 0 }

    /// The newest session with no car, whose day is where the car is given.
    public static func sessionWithoutCar(in entries: [LogbookEntry]) -> LogbookEntry? {
        entries.filter { $0.car.trimmingCharacters(in: .whitespaces).isEmpty }
            .max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }
}
