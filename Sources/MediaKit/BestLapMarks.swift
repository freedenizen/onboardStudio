import Foundation
import ProjectModel
import TelemetryKit

/// Which laps a list of several sessions' laps marks as the best (#844): each session's best lap,
/// as the Logbook decides it, and the quickest of those as the best of them all. A lap the driver
/// left out (#554), and an out or in lap, is never one: the Logbook's best lap is never either.
public struct BestLapMarks: Equatable, Sendable {
    public enum Mark: Equatable, Sendable {
        /// The session's best lap.
        case sessionBest
        /// The session's best lap, and the quickest of all the laps on offer.
        case bestOfAll
    }

    /// A session's laps on offer, by number, with their times, and the lap the Logbook calls its best.
    public struct Session: Equatable, Sendable {
        public var id: String
        public var bestLapNumber: Int?
        public var laps: [Int: Double]

        public init(id: String, bestLapNumber: Int?, laps: [Int: Double]) {
            self.id = id
            self.bestLapNumber = bestLapNumber
            self.laps = laps
        }
    }

    /// A lap of one of the sessions.
    public struct LapKey: Hashable, Sendable {
        public var session: String
        public var lap: Int

        public init(session: String, lap: Int) {
            self.session = session
            self.lap = lap
        }
    }

    /// Each session's best lap on offer, by session.
    public private(set) var sessionBests: [String: Int] = [:]
    /// The quickest of the sessions' best laps, when more than one session has one: with a single
    /// session, its best lap is all there is to say.
    public private(set) var bestOfAll: LapKey?

    public init(sessions: [Session]) {
        var quickest: (lap: LapKey, seconds: Double)?
        for session in sessions {
            // The Logbook's best, only when it is one of the laps on offer.
            guard let number = session.bestLapNumber, let seconds = session.laps[number] else { continue }
            sessionBests[session.id] = number
            if quickest.map({ seconds < $0.seconds }) ?? true {
                quickest = (LapKey(session: session.id, lap: number), seconds)
            }
        }
        if sessionBests.count > 1 { bestOfAll = quickest?.lap }
    }

    /// The mark on lap `number` of session `id`; `nil` for a lap that is not a best.
    public func mark(session id: String, lap number: Int) -> Mark? {
        guard sessionBests[id] == number else { return nil }
        return bestOfAll == LapKey(session: id, lap: number) ? .bestOfAll : .sessionBest
    }

    /// The best lap of `session` as the Logbook reads it (`LogbookEntry.readLaps`): its quickest
    /// complete lap that counts, without the laps `lapMarks` leaves out.
    public static func bestLapNumber(of session: TelemetrySession, lapMarks: [LapMark]) -> Int? {
        var session = session
        session.lapMarks = lapMarks
        return SessionStats(session: session).bestLap?.number
    }

    /// The two laps of `session` a driver would compare (#845): its best lap, as the Logbook reads
    /// it, and the next quickest lap that counts. Never a partial out or in lap, nor a lap
    /// `lapMarks` leaves out; `nil` when fewer than two laps count.
    public static func comparison(in session: TelemetrySession, lapMarks: [LapMark]) -> (lap: Int, compared: Int)? {
        guard let best = bestLapNumber(of: session, lapMarks: lapMarks) else { return nil }
        var session = session
        session.lapMarks = lapMarks
        let next = session.laps.filter { $0.isComplete && $0.number != best }.counting(in: session)
            .compactMap { lap in lap.duration.map { (number: lap.number, seconds: $0) } }
            .min { $0.seconds < $1.seconds }
        return next.map { (best, $0.number) }
    }
}
