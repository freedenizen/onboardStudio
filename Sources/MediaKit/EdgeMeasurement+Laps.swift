import Foundation
import ProjectModel
import TelemetryKit

extension EdgeMeasurement {
    /// What the edges are measured from (#956).
    public struct Laps: Sendable {
        /// The lap they are measured along: the best of its session.
        public let reference: LapProfile
        /// Its session's complete laps, the reference among them: what the road is estimated from where it has no edge.
        public let all: [LapProfile]
        /// The laps, of every session that counts, that say what tarmac looks like, and where the car went and it
        /// certainly is.
        public private(set) var driven: [LapProfile]
        /// Whether the GPS of `driven` is good enough to say so.
        public private(set) var areSound = true

        /// `driven` are `all` when nothing else says where the car went.
        init(reference: LapProfile, all: [LapProfile], driven: [LapProfile]? = nil, areSound: Bool = true) {
            self.reference = reference
            self.all = all
            self.driven = driven ?? all
            self.areSound = areSound
        }

        /// One session's. `nil` for one with no complete lap, or none with a position.
        public init?(of session: TelemetrySession, options: Options = Options()) {
            guard let read = SessionLaps(of: session, options: options) else { return nil }
            self.init([read], of: read)
        }

        /// The flying laps of them all, or where those are fewer than two, and so say nothing together, the complete laps
        /// of one session: the `first`, which is measured along, unless only another has two. Never the out-laps of
        /// several, which agree with each other all along the pit exit.
        private init(_ read: [SessionLaps], of first: SessionLaps) {
            let flying = read.flatMap(\.flying)
            let complete = ([first] + read).first { $0.all.count > 1 } ?? first
            self.init(reference: first.reference, all: first.all, driven: flying.count > 1 ? flying : complete.all)
        }

        /// The laps of `sessions`, each read once by `load`, the reference first. Without that one there is nothing to
        /// measure along: the next best would be, and the edges kept for good. Where it was read and has no lap with a
        /// position, which no other day changes, the next best is.
        ///
        /// Seconds of work: for another thread.
        public static func read(
            _ sessions: EdgeMeasurementPlan.Sessions, options: Options = Options(),
            load: (LogbookEntry) -> TelemetrySession?
        ) -> Reading {
            var (unread, untimed): (Set<UUID>, Set<UUID>) = ([], [])
            func laps(of entry: LogbookEntry) -> SessionLaps? {
                autoreleasepool {
                    guard let session = load(entry) else {
                        unread.insert(entry.id)
                        return nil
                    }
                    if entry.listsLaps(missingFrom: session) { untimed.insert(entry.id) }
                    return SessionLaps(of: session, options: options)
                }
            }
            let reference = laps(of: sessions.reference)
            guard unread.isEmpty else { return Reading(laps: nil, unread: unread) }
            let others = sessions.others.sorted { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }
            let read = [reference].compactMap(\.self) + others.compactMap(laps(of:))
            guard let first = read.first else {
                return Reading(laps: .failure(.noLap), unread: unread, untimed: untimed)
            }
            var found = Laps(read, of: first)
            found.areSound = sessions.areSound
            return Reading(laps: .success(found), unread: unread, untimed: untimed)
        }
    }

    /// What came of reading the sessions' files.
    public struct Reading: Sendable {
        /// `nil` when the file of the session to measure along could not be read, and nothing is to be measured yet.
        public let laps: Result<Laps, Refusal>?
        /// The sessions whose file was not read, a drive unplugged or a file not down from iCloud yet.
        public var unread: Set<UUID> = []
        /// The sessions that were read and had not the laps the Logbook lists: no line times them any more (#981).
        public var untimed: Set<UUID> = []

        /// Whether every file was read. When one was not, the laps are not all there are: they are not kept to measure
        /// from again, and what they could not give holds only while the file is away (`EdgeNote.missing`).
        public var isWhole: Bool { unread.isEmpty }
        /// Whether every session read had the laps the Logbook lists. Where one had not, what they could not give holds
        /// only until a line may time them.
        public var hasAllLaps: Bool { untimed.isEmpty }
    }

    /// One session's laps, as the edges are measured from them.
    private struct SessionLaps {
        let reference: LapProfile
        let all: [LapProfile]
        /// The complete laps with a complete one just before, so not the one that leaves the pits, and with no part of them
        /// at the pace of a pit lane.
        let flying: [LapProfile]

        init?(of session: TelemetrySession, options: Options) {
            let laps = LapDeltas.demotingShortLaps(session.laps, distance: session[.distance])
            let complete = laps.filter { $0.isComplete && $0.end != nil }
            guard let best = LapDeltas.sessionBest(in: session) ?? complete.first,
                let reference = LapProfile(lap: best, in: session), reference.hasPosition
            else { return nil }
            self.reference = reference
            let flying = Set(zip(laps, laps.dropFirst()).filter { $0.isComplete && $1.isComplete }.map(\.1.number))
            let profiles = complete.compactMap { lap in
                (lap.number == best.number ? reference : LapProfile(lap: lap, in: session)).map { (lap.number, $0) }
            }
            all = profiles.map(\.1)
            self.flying = profiles.filter { flying.contains($0.0) }.map(\.1)
                .filter { !Self.isInThePits($0, beside: reference, options: options) }
        }

        /// Whether a lap crawled for a way where the session's best was at speed. Where a pit lane passes the timing line,
        /// the laps in and out of it are complete and follow complete ones, and those of several sessions agree. All of
        /// such a lap is left out, the way up to speed too, and with it one that spun or crept round behind somebody:
        /// there are others. Its time says less: a lap out of the pits is no slower than one in traffic.
        private static func isInThePits(_ lap: LapProfile, beside best: LapProfile, options: Options) -> Bool {
            let reach = max(Int((options.pitStretch / best.stepMeters).rounded(.up)), 1)
            guard lap.count > reach, best.count > reach else { return false }
            // The same share of the way round: no two laps are quite as long.
            let share = Double(best.count - 1 - reach) / Double(max(lap.count - 1 - reach, 1))
            return (0..<lap.count - reach).contains { start in
                let there = min(Int((Double(start) * share).rounded()), best.count - 1 - reach)
                let usual = best.elapsed[there + reach] - best.elapsed[there]
                return (lap.elapsed[start + reach] - lap.elapsed[start]) * options.pitPace > usual
            }
        }
    }

    /// The edges of the circuit in `photo` along `laps`.
    public static func measure(_ photo: AerialPhoto, along laps: Laps?, now: Date = Date()) -> Result<
        TrackEdges, Refusal
    > {
        guard let laps else { return .failure(.noLap) }
        guard let pixels = PicturePixels(photo.background.image) else { return .failure(.notCovered) }
        return measure(pixels, covering: photo.extent, credit: photo.record.credit, along: laps, now: now)
    }
}
