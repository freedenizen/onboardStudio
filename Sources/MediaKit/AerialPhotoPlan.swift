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

    /// The sources to ask again for the very box of a photo that shows a part of the place alone: those that did
    /// not answer when it was fetched, a day after they were last tried.
    public static func sourcesForTheRest(
        at circuit: Circuit, record: AerialPhotoRecord?, now: Date = Date()
    ) -> [AerialPhotoSource] {
        guard let record, record.hasPhoto else { return [] }
        return AerialPhotoSource.covering(circuit).filter { record.shouldAsk($0, now: now) }
    }

    /// What the circuit's card says of its photo: whose it is, that there is none of the place, who did not
    /// answer, or that nobody has open ones there; `nil` while it has not been asked about.
    public static func line(for circuit: Circuit, record: AerialPhotoRecord?) -> String? {
        if let record, record.hasPhoto { return "Aerial photo: \(record.credit)" }
        if let absence = AerialPhotoSource.absence(at: circuit) { return absence }
        guard let record else { return nil }
        let silent = AerialPhotoSource.covering(circuit).filter(record.didNotAnswer)
        guard !silent.isEmpty else { return "No aerial photo for this area" }
        return "No aerial photo yet: \(AerialPhotoSource.asked(silent, joined: .and)) did not answer"
    }

    /// Why Track Edges… has no photo to show: who would be asked for one, or who had none and who did not
    /// answer when they were.
    public static func whyNoPhoto(of circuit: Circuit, record: AerialPhotoRecord?) -> String {
        let covering = AerialPhotoSource.covering(circuit)
        func sentence(_ sources: [AerialPhotoSource], _ rest: String) -> String {
            let who = AerialPhotoSource.asked(sources, joined: .and)
            return who.prefix(1).uppercased() + who.dropFirst() + rest
        }
        let none = covering.filter { record?.hadNone($0) == true }
        let silent = covering.filter { record?.didNotAnswer($0) == true }
        guard record?.hasPhoto == false, !(none + silent).isEmpty else {
            let from =
                covering.count == 1
                ? "The photo comes from \(AerialPhotoSource.asked(covering, joined: .and)), which is sent a box "
                    + "around the circuit and nothing else."
                : "The app asks \(AerialPhotoSource.asked(covering, joined: .and)), one after another until one has "
                    + "it, and sends a box around the circuit and nothing else."
            return "A circuit's edges are measured on its aerial photo, and put right on it. " + from
        }
        let had = sentence(
            none, " had no photo of this circuit when \(none.count == 1 ? "it was" : "they were") last asked")
        guard !silent.isEmpty else { return had + ", so there is nothing to measure the edges on." }
        return (none.isEmpty ? "" : had + ". ") + sentence(silent, " did not answer, and may have one.")
    }

    /// The circuits of the sessions added since `since` that somebody may have a photo of and that have none,
    /// or have one these sessions' laps have not been held against, or one of a part of the place whose rest
    /// somebody who did not answer may have.
    public static func due(
        in entries: [LogbookEntry], since: Date, records: [String: AerialPhotoRecord], now: Date = Date()
    ) -> [Due] {
        let recent = entries.filter { $0.added >= since }
        return Dictionary(grouping: recent) { $0.circuitID ?? "" }.compactMap { id, entries -> Due? in
            guard let circuit = circuit(forKey: id) else { return nil }
            let record = records[id]
            guard !sources(at: circuit, record: record, now: now).isEmpty else { return nil }
            // One of a part of the place, whose rest is to be asked for again, is due whatever it was held against.
            guard sourcesForTheRest(at: circuit, record: record, now: now).isEmpty else {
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
