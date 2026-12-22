import Foundation
import ProjectModel
import TelemetryKit

/// What the app remembers of a configuration whose edges it does not have (#918), so that it does not
/// measure the same laps on the same photo at every launch, nor bring back edges somebody took away.
public struct EdgeNote: Codable, Equatable, Sendable {
    /// The session and the photo that were tried.
    public var session: UUID?
    public var picture: String?
    /// Why they gave nothing; `nil` too for a reason a later build has and this one does not know.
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

    /// Read as far as it can be: what cannot be must not bring back edges that somebody took away.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try? c.decodeIfPresent(UUID.self, forKey: .session)
        picture = try? c.decodeIfPresent(String.self, forKey: .picture)
        refusal = try? c.decodeIfPresent(EdgeMeasurement.Refusal.self, forKey: .refusal)
        isRemoved = (try? c.decode(Bool.self, forKey: .isRemoved)) ?? c.contains(.isRemoved)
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

    /// Whether what came of measuring `due` is still wanted when it is done, by what is due `now`: not when
    /// somebody has removed the edges or drawn some meanwhile, or another session or photo has come, which is
    /// measured in its turn.
    public static func isWanted(_ due: Due, now: [Due]) -> Bool {
        now.contains { $0.key == due.key && $0.entry.id == due.entry.id && $0.picture == due.picture }
    }
}

extension AerialPhotoStore {
    private var notesURL: URL { directory.appending(path: "edge-notes.json") }

    /// What is remembered of each configuration, by its key; `nil` when there is a file and it cannot be read, so
    /// that nobody knows whose edges were taken away.
    ///
    /// Each note is read by itself. One that is no note at all counts as edges taken away, the one thing
    /// that must not be forgotten.
    public func edgeNotes() -> [String: EdgeNote]? {
        guard let file = try? edgeNotesFile() else { return nil }
        return file.mapValues { value in
            (try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed))
                .flatMap { try? JSONDecoder().decode(EdgeNote.self, from: $0) } ?? EdgeNote(isRemoved: true)
        }
    }

    /// Remembers `note` of the configuration keyed `key`, or forgets it for `nil`. Every other one stays in
    /// the file as it is, whether or not this build understands it; a file that cannot be read is left alone,
    /// and throws.
    public func setEdgeNote(_ note: EdgeNote?, for key: String) throws {
        var file = try edgeNotesFile()
        guard edgeNotes()?[key] != note else { return }
        file[key] = try note.map { try JSONSerialization.jsonObject(with: JSONEncoder().encode($0)) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys])
            .write(to: notesURL, options: .atomic)
    }

    /// The file as it is; empty when there is none.
    private func edgeNotesFile() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: notesURL.path) else { return [:] }
        guard let notes = try JSONSerialization.jsonObject(with: Data(contentsOf: notesURL)) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return notes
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
