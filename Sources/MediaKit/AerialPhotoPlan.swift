import Foundation
import ProjectModel
import TelemetryKit

/// Which circuits' photos the logbook's sessions call for (#918).
public enum AerialPhotoPlan {
    /// What is known of the driver's own keys (#942), each by its source's id: which there are, which of them the
    /// publisher did not take when it was last asked, and which the keychain did not give. A new key is not among
    /// those.
    public struct Keys: Equatable, Sendable {
        public var entered: Set<String>
        public var refused: Set<String>
        public var notRead: Set<String>

        public init(entered: Set<String> = [], refused: Set<String> = [], notRead: Set<String> = []) {
            self.entered = entered
            self.refused = refused
            self.notRead = notRead
        }

        public static let none = Keys()

        /// Whether `source` wants a key and there is none.
        public func isMissing(for source: AerialPhotoSource) -> Bool {
            source.key != nil && !entered.contains(source.id)
        }

        public func isRefused(for source: AerialPhotoSource) -> Bool {
            source.key != nil && entered.contains(source.id) && refused.contains(source.id)
        }

        public func isNotRead(for source: AerialPhotoSource) -> Bool {
            source.key != nil && entered.contains(source.id) && notRead.contains(source.id)
        }

        /// Whether `source` can be asked with the key there is, or wants none.
        public func isUsable(for source: AerialPhotoSource) -> Bool {
            !isMissing(for: source) && !isRefused(for: source) && !isNotRead(for: source)
        }
    }

    /// Those covering the circuit that can be asked with the keys there are, and by hand also one whose key was
    /// refused or not read: a new key can take a while to work, and a keychain can be unlocked.
    public static func askable(at circuit: Circuit, keys: Keys, byHand: Bool = false) -> [AerialPhotoSource] {
        AerialPhotoSource.covering(circuit).filter { byHand ? !keys.isMissing(for: $0) : keys.isUsable(for: $0) }
    }

    /// A circuit to ask about, and the sessions whose laps say where its track is.
    public struct Due: Equatable, Sendable {
        public var circuit: Circuit
        /// The newest session of each configuration: they share a place and not every road in it.
        public var sessions: [LogbookEntry]
        /// The newest of all the sessions counted, for the record to say it has been held against them.
        public var through: Date
    }

    /// The circuit keyed `key`, when it can have a photo: one the catalogue knows. A place named by hand may
    /// be anywhere, so it is never asked about.
    public static func circuit(forKey key: String) -> Circuit? {
        CircuitCatalog.circuit(id: CircuitKey.base(of: key))
    }

    /// The sources to ask about `circuit`, in order; empty when none has photos there, or all said lately that
    /// they have none of it. `byHand` asks those again too. To widen a photo there is, its own source is first.
    /// One that wants a key is among them when there is one.
    public static func sources(
        at circuit: Circuit, record: AerialPhotoRecord?, keys: Keys = .none, byHand: Bool = false, now: Date = Date()
    ) -> [AerialPhotoSource] {
        let covering = askable(at: circuit, keys: keys, byHand: byHand)
        guard let record else { return covering }
        guard record.hasPhoto else { return byHand ? covering : covering.filter { record.shouldAsk($0, now: now) } }
        return covering.filter { $0.id == record.source } + covering.filter { $0.id != record.source }
    }

    /// The sources to ask again for the very box of a photo that shows a part of the place alone: those that did
    /// not answer when it was fetched, a day after they were last tried.
    public static func sourcesForTheRest(
        at circuit: Circuit, record: AerialPhotoRecord?, keys: Keys = .none, now: Date = Date()
    ) -> [AerialPhotoSource] {
        guard let record, record.hasPhoto else { return [] }
        return askable(at: circuit, keys: keys).filter { record.shouldAsk($0, now: now) }
    }

    /// The circuits of the sessions added since `since` that somebody may have a photo of and that have none,
    /// or have one these sessions' laps have not been held against, or one of a part of the place whose rest
    /// somebody who did not answer may have.
    public static func due(
        in entries: [LogbookEntry], since: Date, records: [String: AerialPhotoRecord], keys: Keys = .none,
        now: Date = Date()
    ) -> [Due] {
        let recent = entries.filter { $0.added >= since }
        return Dictionary(grouping: recent) { $0.circuitID ?? "" }.compactMap { id, entries -> Due? in
            guard let circuit = circuit(forKey: id) else { return nil }
            let record = records[id]
            guard !sources(at: circuit, record: record, keys: keys, now: now).isEmpty else { return nil }
            // One of a part of the place, whose rest is to be asked for again, is due whatever it was held against.
            guard sourcesForTheRest(at: circuit, record: record, keys: keys, now: now).isEmpty else {
                return due(at: circuit, in: entries)
            }
            let through = record.flatMap { $0.hasPhoto ? $0.sessionsThrough : nil } ?? .distantPast
            return due(at: circuit, in: entries.filter { $0.added > through })
        }
        .sorted { $0.through > $1.through }
    }

    /// `circuit`'s photo from every session there, whenever it was added: what asking by hand uses.
    public static func due(at circuit: Circuit, in entries: [LogbookEntry]) -> Due? {
        // A course laid out at a venue is a place of its own each time (#552), not the circuit.
        let here = entries.filter { $0.circuitID == circuit.id && $0.course == nil }.sorted { $0.added > $1.added }
        guard let newest = here.first else { return nil }
        var seen: Set<String> = []
        let sessions = here.filter { seen.insert(LogbookFilter.circuitKey(of: $0)).inserted }
        return Due(circuit: circuit, sessions: sessions, through: newest.added)
    }
}

// MARK: - Where the laps are

extension AerialPhotoPlan {
    /// The space the laps of `sessions` took together, for a picture of `circuit` from `sources`. Each group is a
    /// configuration's, and gives the first of its sessions that was driven there. One that was not has no say, unless
    /// none was. `driven` reads the space one session's laps took, `nil` when it cannot be read.
    ///
    /// The `sources` must be those that will be asked: laps are at a circuit only as far as one of them reaches.
    @MainActor public static func laps(
        of sessions: [[LogbookEntry]], at circuit: Circuit, from sources: [AerialPhotoSource],
        driven: @MainActor (LogbookEntry) async -> GeoBox?
    ) async -> GeoBox? {
        var together: GeoBox?
        var elsewhere: GeoBox?
        for configuration in sessions {
            for entry in configuration {
                guard let laps = await driven(entry) else { continue }
                guard AerialPhotoLookup.box(for: laps, at: circuit, from: sources) != nil else {
                    elsewhere = laps
                    continue
                }
                together = together?.union(laps) ?? laps
                break
            }
        }
        return together ?? elsewhere
    }
}
