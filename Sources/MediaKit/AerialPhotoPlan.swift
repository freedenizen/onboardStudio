import Foundation
import ProjectModel
import TelemetryKit

/// Which circuits' photos the logbook's sessions call for (#918).
public enum AerialPhotoPlan {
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
    public static func sources(
        at circuit: Circuit, record: AerialPhotoRecord?, byHand: Bool = false, now: Date = Date()
    ) -> [AerialPhotoSource] {
        let covering = AerialPhotoSource.covering(circuit)
        guard let record else { return covering }
        guard record.hasPhoto else { return byHand ? covering : covering.filter { record.shouldAsk($0, now: now) } }
        return covering.filter { $0.id == record.source } + covering.filter { $0.id != record.source }
    }

    /// What the circuit's card says of its photo: whose it is, that there is none of the place, or that
    /// nobody has open ones there; `nil` while it has not been asked about.
    public static func line(for circuit: Circuit, record: AerialPhotoRecord?) -> String? {
        if let record, record.hasPhoto { return "Aerial photo: \(record.credit)" }
        return AerialPhotoSource.absence(at: circuit) ?? record.map { _ in "No aerial photo for this area" }
    }

    /// The circuits of the sessions added since `since` that somebody may have a photo of and that have none,
    /// or have one these sessions' laps have not been held against.
    public static func due(
        in entries: [LogbookEntry], since: Date, records: [String: AerialPhotoRecord], now: Date = Date()
    ) -> [Due] {
        let recent = entries.filter { $0.added >= since }
        return Dictionary(grouping: recent) { $0.circuitID ?? "" }.compactMap { id, entries -> Due? in
            guard let circuit = circuit(forKey: id) else { return nil }
            let record = records[id]
            guard !sources(at: circuit, record: record, now: now).isEmpty else { return nil }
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
