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
        public init?(of session: TelemetrySession) {
            guard let read = SessionLaps(of: session) else { return nil }
            self.init(read)
        }

        private init(_ read: SessionLaps) {
            self.init(reference: read.reference, all: read.all, driven: read.flying.isEmpty ? nil : read.flying)
        }

        /// The laps of `sessions`, each read once by `load`, the reference first. Where that has no file to read or no lap
        /// to measure along, the next best is measured along instead. `nil` when none could be read.
        ///
        /// Seconds of work: for another thread.
        public static func read(
            _ sessions: EdgeMeasurementPlan.Sessions, load: (LogbookEntry) -> TelemetrySession?
        ) -> Result<Laps, Refusal>? {
            let others = sessions.others.sorted { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }
            var wasRead = false
            let read = ([sessions.reference] + others).compactMap { entry -> SessionLaps? in
                autoreleasepool {
                    guard let session = load(entry) else { return nil }
                    wasRead = true
                    return SessionLaps(of: session)
                }
            }
            guard let first = read.first else { return wasRead ? .failure(.noLap) : nil }
            var laps = Laps(first)
            laps.areSound = sessions.areSound
            // An out-lap counts for a session by itself and not among others: those of several agree with each other all
            // along the pit exit.
            let flying = read.flatMap(\.flying)
            if !flying.isEmpty { laps.driven = flying }
            return .success(laps)
        }
    }

    /// One session's laps, as the edges are measured from them.
    private struct SessionLaps {
        let reference: LapProfile
        let all: [LapProfile]
        /// The complete laps with a complete one just before, so not the one that leaves the pits.
        let flying: [LapProfile]

        init?(of session: TelemetrySession) {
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
