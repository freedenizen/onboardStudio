import Foundation
import ProjectModel
import TelemetryKit

// MARK: - Satellite pictures to measure on, where there is no open photo (#942)

extension AerialPhotoPlan {
    /// Whether the circuit's edges may be measured on a company's satellite picture: it has no photo, and every
    /// publisher of open ones that covers it, those that want a key too, has said lately that it has none. One that
    /// did not answer, or that there is no key for yet, may still have one, and is asked first.
    public static func mayMeasureOnSatellite(
        at circuit: Circuit, record: AerialPhotoRecord?, now: Date = Date()
    ) -> Bool {
        guard record?.hasPhoto != true else { return false }
        return AerialPhotoSource.covering(circuit).allSatisfy { source in
            record.map { $0.hadNone(source) && !$0.shouldAsk(source, now: now) } ?? false
        }
    }

    /// The companies to ask for a picture to measure on, in the order Settings lists them: those there is a key for,
    /// also one that was refused or not read, as they are only ever asked by hand.
    public static func measuringSources(
        at circuit: Circuit, record: AerialPhotoRecord?, keys: Keys, now: Date = Date()
    ) -> [AerialPhotoSource] {
        guard mayMeasureOnSatellite(at: circuit, record: record, now: now) else { return [] }
        return AerialPhotoSource.measuring.filter { !keys.isMissing(for: $0) }
    }

    /// The sessions whose laps say what a picture of `circuit` must show, by configuration and the newest first, but for
    /// the one the edges are measured along, `entry`, which comes before the others of its own. A picture is not kept
    /// and nobody widens it later, so one session that turns out to be of somewhere else must not stand for the rest.
    public static func sessionsToMeasure(
        at circuit: Circuit, in entries: [LogbookEntry], showing entry: LogbookEntry
    ) -> [[LogbookEntry]] {
        let others = entries.filter { $0.circuitID == circuit.id && $0.course == nil && $0.id != entry.id }
            .sorted { $0.added > $1.added }
        let shown = LogbookFilter.circuitKey(of: entry)
        let configurations = Dictionary(grouping: others, by: LogbookFilter.circuitKey(of:))
        return [[entry] + (configurations[shown] ?? [])]
            + configurations.filter { $0.key != shown }.sorted { $0.key < $1.key }.map(\.value)
    }

    /// The company whose key is wanted to measure the edges on its picture, when no other can be asked: the first
    /// whose key was refused or not read, or the first of all with no key entered.
    public static func measuringKeyWanted(
        at circuit: Circuit, record: AerialPhotoRecord?, keys: Keys, now: Date = Date()
    ) -> KeyWanted? {
        guard mayMeasureOnSatellite(at: circuit, record: record, now: now) else { return nil }
        let sources = AerialPhotoSource.measuring
        guard !sources.contains(where: keys.isUsable(for:)) else { return nil }
        if let refused = sources.first(where: keys.isRefused(for:)) {
            return KeyWanted(source: refused, reason: .refused)
        }
        if let notRead = sources.first(where: keys.isNotRead(for:)) {
            return KeyWanted(source: notRead, reason: .notRead)
        }
        return sources.first.map { KeyWanted(source: $0, reason: .missing) }
    }

    /// What the circuit's card adds to there being no photo: that the edges can be measured all the same, and why there
    /// is still nothing under Replay when they are. `nil` where an open photo may yet be had.
    public static func measuringLine(
        for circuit: Circuit, record: AerialPhotoRecord?, keys: Keys, now: Date = Date()
    ) -> String? {
        guard mayMeasureOnSatellite(at: circuit, record: record, now: now) else { return nil }
        let entered = measuringSources(at: circuit, record: record, keys: keys, now: now)
        guard !entered.isEmpty else {
            return
                "Track Edges… can measure on a satellite picture instead, with a \(names(AerialPhotoSource.measuring)) "
                + "key of your own."
        }
        if let trouble = measuringKeyWanted(at: circuit, record: record, keys: keys, now: now) {
            let company = names([trouble.source])
            let why =
                trouble.reason == .refused
                ? "\(company) refused your key" : "The keychain did not give your \(company) key"
            return why + ", so there is no satellite picture to measure the edges on"
        }
        return "Track Edges… can measure on a satellite picture from \(names(entered)). It is not kept, so Replay has "
            + "no photo of this circuit to lay under the road."
    }

    /// What Track Edges… says before a picture is asked for: who would be, what it takes and what becomes of it.
    public static func measuringOffer(
        at circuit: Circuit, record: AerialPhotoRecord?, keys: Keys, now: Date = Date()
    ) -> String {
        let absence =
            AerialPhotoSource.absence(at: circuit) ?? "Nobody who has open aerial photos has one of this circuit"
        let entered = measuringSources(at: circuit, record: record, keys: keys, now: now)
        guard !entered.isEmpty else {
            return absence + ". Its edges can be measured on a satellite picture from "
                + "\(names(AerialPhotoSource.measuring)) instead, with a key of your own. Enter one in Settings, which "
                + "says what that means."
        }
        let order = entered.compactMap(\.measuringOnly?.company).joined(separator: ", and then ")
        let most = entered.compactMap(\.measuringOnly?.mostRequests).max() ?? 0
        return absence + ". Its edges can be measured on a satellite picture instead. The app asks \(order), and sends "
            + "your key and which squares of the map lie round the circuit. The picture is not kept: each time you "
            + "want it here it is asked for again, with up to "
            + "\(most.formatted(.number.locale(Locale(identifier: "en_US")))) requests on your account."
    }

    /// Why there is no photo to lay under Replay's road: `nil` while there is no more to say than that there is none.
    public static func whyNoGround(at circuit: Circuit, record: AerialPhotoRecord?, edges: TrackEdges?) -> String? {
        guard record?.hasPhoto != true, let company = edges?.measuringCompany else { return nil }
        return "This circuit's edges were measured on a picture from \(company), which is not kept, so there is no "
            + "aerial photo to lay under the road"
    }

    private static func names(_ sources: [AerialPhotoSource]) -> String {
        sources.compactMap(\.measuringOnly?.company)
            .formatted(.list(type: .or).locale(Locale(identifier: "en_US")))
    }
}
