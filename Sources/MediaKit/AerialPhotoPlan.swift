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

    /// The circuit keyed `key`, when its photo can be asked for: one the catalogue knows, in the
    /// service's coverage. A place named by hand may be anywhere, so it is never asked about.
    public static func circuit(forKey key: String) -> Circuit? {
        CircuitCatalog.circuit(id: CircuitKey.base(of: key)).flatMap { AerialPhotoLookup.covers($0) ? $0 : nil }
    }

    /// The circuits of the sessions added since `since` that have no photo and were not found to have
    /// none in the last 30 days, or have one these sessions' laps have not been held against.
    public static func due(
        in entries: [LogbookEntry], since: Date, records: [String: AerialPhotoRecord], now: Date = Date()
    ) -> [Due] {
        let recent = entries.filter { $0.added >= since }
        return Dictionary(grouping: recent) { $0.circuitID ?? "" }.compactMap { id, entries -> Due? in
            guard let circuit = circuit(forKey: id) else { return nil }
            let record = records[id]
            if let record, !record.hasPhoto, !record.shouldAskAgain(now: now) { return nil }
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
