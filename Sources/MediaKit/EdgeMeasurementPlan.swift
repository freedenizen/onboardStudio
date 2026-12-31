import Foundation
import ProjectModel
import TelemetryKit

/// What the app remembers of a configuration whose edges it does not have (#918), so that it does not
/// measure the same laps on the same photo at every launch, nor bring back edges somebody took away.
public struct EdgeNote: Codable, Equatable, Sendable {
    /// The newest session that had a say, and the photo, that were tried.
    public var session: UUID?
    public var picture: String?
    /// Why they gave nothing; `nil` too for a reason a later build has and this one does not know.
    public var refusal: EdgeMeasurement.Refusal?
    /// Somebody removed the edges: only asking for them measures again.
    public var isRemoved: Bool
    /// The sessions they were tried without (#992), whose laps were not to be had. Empty too in a note of an earlier
    /// build, which kept none then.
    public var missing: [Missing]

    /// A session whose laps were not to be had, and what it was tried with: tried again when that is another.
    public struct Missing: Codable, Equatable, Sendable {
        public var session: UUID
        /// What its file was read with and had no laps (#981); `nil` for a file that was not there.
        public var tried: LapsSource?

        public init(session: UUID, tried: LapsSource?) {
            self.session = session
            self.tried = tried
        }

        /// The same, whatever the file.
        public var withoutFile: Missing { .init(session: session, tried: tried?.withoutFile) }
    }

    /// What says which laps the file of a session has when it is read.
    public struct LapsSource: Codable, Equatable, Sendable {
        /// How it is read, by its `SessionReading.figuresKey`.
        public var mappingKey: String
        public var lines: LapLines
        /// The file itself: one that was cut short, and is whole later at the same place, has laps then.
        public var file: FileMark?

        public init(mappingKey: String = "", lines: LapLines = LapLines(), file: FileMark? = nil) {
            self.mappingKey = mappingKey
            self.lines = lines
            self.file = file
        }

        public var withoutFile: LapsSource { .init(mappingKey: mappingKey, lines: lines) }
    }

    /// What tells a file from the one that was at its place before, without opening it.
    public struct FileMark: Codable, Equatable, Sendable {
        public var bytes: Int
        /// In whole milliseconds since 1970, which a note keeps exactly.
        public var modified: Int

        /// `nil` when the file does not say, or is not there.
        public init?(of file: URL) {
            guard let about = try? FileManager.default.attributesOfItem(atPath: file.resolvingSymlinksInPath().path),
                let bytes = about[.size] as? Int, let modified = about[.modificationDate] as? Date
            else { return nil }
            self.bytes = bytes
            self.modified = Int((modified.timeIntervalSince1970 * 1000).rounded())
        }
    }

    public init(
        session: UUID? = nil, picture: String? = nil, refusal: EdgeMeasurement.Refusal? = nil, isRemoved: Bool = false,
        missing: [Missing] = []
    ) {
        self.session = session
        self.picture = picture
        self.refusal = refusal
        self.isRemoved = isRemoved
        self.missing = missing
    }

    /// Read as far as it can be: what cannot be must not bring back edges that somebody took away.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try? c.decodeIfPresent(UUID.self, forKey: .session)
        picture = try? c.decodeIfPresent(String.self, forKey: .picture)
        refusal = try? c.decodeIfPresent(EdgeMeasurement.Refusal.self, forKey: .refusal)
        isRemoved = (try? c.decode(Bool.self, forKey: .isRemoved)) ?? c.contains(.isRemoved)
        missing = []
        do {
            missing = try c.decodeIfPresent([Missing].self, forKey: .missing) ?? []
        } catch {
            // Nobody knows what it waits for: tried once more, rather than never.
            session = nil
        }
    }

}

extension [EdgeNote.Missing] {
    /// Whether these are as they were tried, so that measuring again would find what it did: `source` gives what each of
    /// `sessions` would be read with now, and `nil` for a file that is not there. One that has no say any more is not
    /// waited for.
    public func areAsTried(
        in sessions: EdgeMeasurementPlan.Sessions, source: (LogbookEntry) -> EdgeNote.LapsSource?
    ) -> Bool {
        allSatisfy { missing in
            guard let entry = sessions.all.first(where: { $0.id == missing.session }), let now = source(entry) else {
                return true
            }
            return now == missing.tried
        }
    }
}

/// Which configurations' edges can be measured without anybody asking (#918).
public enum EdgeMeasurementPlan {
    public struct Due: Equatable, Sendable {
        /// `LogbookFilter.circuitKey`: the circuit and its configuration.
        public var key: String
        public var circuit: Circuit
        /// The sessions whose laps they are measured from.
        public var sessions: Sessions
        /// The photo's file, for the note when they cannot be.
        public var picture: String

        /// What tells one measuring from another: the configuration, the photo and every session with a say.
        public var attempt: String { "\(key)|\(picture)|\(sessions.identity)" }

        /// What to remember when there are no edges for `refusal`: with the sessions whose file was not there, or was
        /// without the laps the Logbook lists (#981), so that it is tried again when they have them and not before
        /// (#992). `tried` is what each was read with, as it was before that, and `source` what it would be now.
        ///
        /// `nil` when nothing was measured, or a file is there and could not be read: it may be not down from iCloud,
        /// and nothing says when it can be.
        public func note(
            of refusal: EdgeMeasurement.Refusal, from reading: EdgeMeasurement.Reading,
            tried: [UUID: EdgeNote.LapsSource] = [:], source: (LogbookEntry) -> EdgeNote.LapsSource? = { _ in nil }
        ) -> EdgeNote? {
            guard reading.laps != nil else { return nil }
            var missing: [EdgeNote.Missing] = []
            for entry in sessions.all {
                if reading.unread.contains(entry.id) {
                    guard source(entry) == nil else { return nil }
                    missing.append(.init(session: entry.id, tried: nil))
                } else if reading.untimed.contains(entry.id) {
                    guard let tried = tried[entry.id] else { return nil }
                    missing.append(.init(session: entry.id, tried: tried))
                }
            }
            return EdgeNote(session: sessions.newest.id, picture: picture, refusal: refusal, missing: missing)
        }

        /// The sessions `reading` had no laps of, and what each was `tried` with.
        public func missing(
            from reading: EdgeMeasurement.Reading, tried: [UUID: EdgeNote.LapsSource]
        ) -> [EdgeNote.Missing] {
            sessions.all.filter { reading.unread.contains($0.id) || reading.untimed.contains($0.id) }
                .map { .init(session: $0.id, tried: tried[$0.id]) }
        }
    }

    /// A configuration's sessions, for its edges (#956): the one whose best lap they are measured along and shown
    /// along, and those whose laps say with it where the car went. The one answer to both, however they come to be
    /// measured: by themselves (`due`), or in Track Edges… (#963).
    public struct Sessions: Equatable, Sendable {
        /// With the best lap here, of the sessions whose GPS is good enough to say, or of them all where none is.
        public var reference: LogbookEntry
        /// The others that count, the newest first.
        public var others: [LogbookEntry]
        /// The one added last of all that have a say, so the `reference` where no GPS is sound: with another, edges that
        /// could not be measured are tried again.
        public var newest: LogbookEntry
        /// Whether their GPS says where the car went. Not when it is poor in every session here: there is then only the
        /// `reference`, and nothing is taken for road because its laps went there.
        public var areSound: Bool
        /// Whether there is a better lap here, in a session that does not count for its poor GPS.
        public var leaveOutTheBest: Bool

        /// Every session that has a say, the `reference` first.
        public var all: [LogbookEntry] { [reference] + others }

        /// Every session that has a say, and in what part.
        var identity: String {
            ([reference.id, newest.id] + others.map(\.id)).map(\.uuidString).joined(separator: "|") + "|\(areSound)"
        }
    }

    /// How many sessions' laps say where the car went: the newest, and the one with the best lap where it is an
    /// older one. Each file is read again for it, a second or so of work, and a few days' laps say as much as all.
    public static let mostSessions = 12

    /// The sessions at the configuration keyed `key`; `nil` for none with a timed lap. One whose GPS the Logbook rates
    /// poor against `gps` (Settings ▸ GPS) counts for nothing here while another does not: a line metres off the road
    /// finds edges that are not the road's. Where all are poor there is only the one with the best lap: it is what the
    /// sheet draws, and it does not change with every day added, as the newest does, while edges once kept stay.
    public static func sessions(
        at key: String, in entries: [LogbookEntry], gps: GPSQuality.Options = .init()
    ) -> Sessions? {
        let timed = entries.filter { isTimed($0) && LogbookFilter.circuitKey(of: $0) == key }
        func best(of entries: [LogbookEntry]) -> LogbookEntry? {
            entries.min { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }
        }
        let sound = timed.filter { $0.gpsCarriesCornerAdvice(gps) }
        guard let reference = best(of: sound) ?? best(of: timed) else { return nil }
        let newest = sound.max { $0.added < $1.added } ?? reference
        let others = sound.sorted { $0.added > $1.added }.prefix(mostSessions).filter { $0.id != reference.id }
        return Sessions(
            reference: reference, others: others, newest: newest,
            areSound: !sound.isEmpty, leaveOutTheBest: best(of: timed)?.id != reference.id)
    }

    /// A course laid out at a venue is a place of its own each time (#552), not the circuit.
    private static func isTimed(_ entry: LogbookEntry) -> Bool {
        entry.course == nil && entry.bestLap != nil && entry.circuitID != nil
    }

    /// The configurations with a photo, a timed session and no edges. Each is measured from its own `sessions`; one
    /// that was refused is not tried again until another session with a say or another photo comes, or the laps of one
    /// it was tried without (#992), by what `source` says each would be read with now. Edges that are there, measured
    /// or adjusted or somebody else's, are left alone.
    public static func due(
        in entries: [LogbookEntry], photos: [String: AerialPhotoRecord], notes: [String: EdgeNote],
        gps: GPSQuality.Options = .init(), source: (LogbookEntry) -> EdgeNote.LapsSource?, hasEdges: (String) -> Bool
    ) -> [Due] {
        Set(entries.filter(isTimed).map(LogbookFilter.circuitKey(of:))).compactMap { key -> Due? in
            guard let circuit = AerialPhotoPlan.circuit(forKey: key), let record = photos[circuit.id],
                record.hasPhoto, let picture = record.picture, let sessions = sessions(at: key, in: entries, gps: gps)
            else { return nil }
            guard !hasEdges(key) else { return nil }
            if let note = notes[key] {
                guard !note.isRemoved else { return nil }
                let isTried = note.session == sessions.newest.id && note.picture == picture
                guard !isTried || !note.missing.areAsTried(in: sessions, source: source) else { return nil }
            }
            return Due(key: key, circuit: circuit, sessions: sessions, picture: picture)
        }
        .sorted { ($0.sessions.newest.added, $0.key) > ($1.sessions.newest.added, $1.key) }
    }

    /// Whether what came of measuring `due` is still wanted when it is done, by what is due `now`: not when
    /// somebody has removed the edges or drawn some meanwhile, or another session or photo has come, which is
    /// measured in its turn.
    public static func isWanted(_ due: Due, now: [Due]) -> Bool {
        now.contains { $0.attempt == due.attempt }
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
