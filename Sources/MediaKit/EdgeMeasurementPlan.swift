import Foundation
import ProjectModel
import TelemetryKit

/// What the app remembers of a configuration whose edges it does not have (#918), so that it does not
/// measure the same laps on the same photo at every launch, nor bring back edges somebody took away.
public struct EdgeNote: Codable, Equatable, Sendable {
    /// The session and the photo that were tried.
    public var session: UUID?
    public var picture: String?
    /// Why they gave nothing.
    public var refusal: EdgeMeasurement.Refusal?
    /// Somebody removed the edges: only asking for them measures again.
    public var isRemoved: Bool

    public init(
        session: UUID? = nil, picture: String? = nil, refusal: EdgeMeasurement.Refusal? = nil, isRemoved: Bool = false
    ) {
        self.session = session
        self.picture = picture
        self.refusal = refusal
        self.isRemoved = isRemoved
    }
}

/// Which configurations' edges can be measured without anybody asking (#918).
public enum EdgeMeasurementPlan {
    public struct Due: Equatable, Sendable {
        /// `LogbookFilter.circuitKey`: the circuit and its configuration.
        public var key: String
        public var circuit: Circuit
        /// The session whose laps they are measured along.
        public var entry: LogbookEntry
        /// The photo's file, for the note when they cannot be.
        public var picture: String
    }

    /// The configurations with a photo, a timed session and no edges. Each is measured from its own newest
    /// session; one that was refused is not tried again, and nor are older ones, until another session or
    /// another photo comes. Edges that are there, measured or adjusted or somebody else's, are left alone.
    public static func due(
        in entries: [LogbookEntry], photos: [String: AerialPhotoRecord], notes: [String: EdgeNote],
        hasEdges: (String) -> Bool
    ) -> [Due] {
        // A course laid out at a venue is a place of its own each time (#552), not the circuit.
        let timed = entries.filter { $0.course == nil && $0.bestLap != nil && $0.circuitID != nil }
        return Dictionary(grouping: timed, by: LogbookFilter.circuitKey(of:)).compactMap { key, entries -> Due? in
            guard let circuit = AerialPhotoPlan.circuit(forKey: key), let record = photos[circuit.id],
                record.hasPhoto, let picture = record.picture,
                let entry = entries.max(by: { $0.added < $1.added })
            else { return nil }
            if let note = notes[key] {
                guard !note.isRemoved, note.session != entry.id || note.picture != picture else { return nil }
            }
            guard !hasEdges(key) else { return nil }
            return Due(key: key, circuit: circuit, entry: entry, picture: picture)
        }
        .sorted { ($0.entry.added, $0.key) > ($1.entry.added, $1.key) }
    }
}

extension AerialPhotoStore {
    private var notesURL: URL { directory.appending(path: "edge-notes.json") }

    /// What is remembered of each configuration, by its key; nothing when it cannot be read.
    public func edgeNotes() -> [String: EdgeNote] {
        (try? Data(contentsOf: notesURL)).flatMap { try? JSONDecoder().decode([String: EdgeNote].self, from: $0) }
            ?? [:]
    }

    /// Remembers `note` of the configuration keyed `key`, or forgets it for `nil`.
    public func setEdgeNote(_ note: EdgeNote?, for key: String) throws {
        var notes = edgeNotes()
        guard notes[key] != note else { return }
        notes[key] = note
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(notes).write(to: notesURL, options: .atomic)
    }
}

extension EdgeMeasurement {
    /// What the edges are measured along: a session's best lap, and with it every complete lap.
    public struct Laps: Sendable {
        public let reference: LapProfile
        public let all: [LapProfile]

        /// `nil` for a session with no complete lap, or none with a position.
        public init?(of session: TelemetrySession) {
            let complete = LapDeltas.demotingShortLaps(session.laps, distance: session[.distance])
                .filter { $0.isComplete && $0.end != nil }
            guard let best = LapDeltas.sessionBest(in: session) ?? complete.first,
                let reference = LapProfile(lap: best, in: session), reference.hasPosition
            else { return nil }
            self.reference = reference
            all = complete.compactMap { $0.number == best.number ? reference : LapProfile(lap: $0, in: session) }
        }
    }

    /// The edges of the circuit in `photo` along a session's laps.
    public static func measure(_ photo: AerialPhoto, along laps: Laps?, now: Date = Date()) -> Result<
        TrackEdges, Refusal
    > {
        guard let laps else { return .failure(.noLap) }
        guard let pixels = PicturePixels(photo.background.image) else { return .failure(.notCovered) }
        return measure(
            pixels, covering: photo.extent, credit: photo.record.credit, reference: laps.reference, laps: laps.all,
            now: now)
    }
}
