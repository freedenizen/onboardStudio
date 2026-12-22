import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

extension UITestSupport {
    /// `ONBOARD_TEST_AERIAL_DIR`: a scratch folder for circuits' aerial photos (#918), so a test starts
    /// with none and leaves none. `nil` outside the UI tests.
    static var aerialDirectory: URL? {
        guard isActive else { return nil }
        return ProcessInfo.processInfo.environment["ONBOARD_TEST_AERIAL_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
    }
}

extension AerialPhotoStore {
    /// The photos the app keeps; under UI tests a folder of the test's own.
    static var app: AerialPhotoStore { AerialPhotoStore(directory: UITestSupport.aerialDirectory) }
}

/// The request for a circuit's aerial photo (#918), to a service of `AerialPhotoSource`. Under UI tests
/// nothing is sent: an invented picture comes back.
enum AerialPhotoService {
    /// The one way out, for a photo and for the check of a key.
    static var answer: @Sendable (URLRequest) async throws -> AerialPhotoFetcher.Answer {
        guard UITestSupport.isActive else { return { try await AerialPhotoRequest.answer(to: $0) } }
        let fixtures = UITestSupport.fixtures?.appending(path: ".aerial")
        return { request in
            guard let url = request.url else { throw AerialPhotoLookup.Failure.unreadable }
            if let keyed = AerialPhotoSource.keyed.first(where: { $0.isOwn(url) }) {
                return try UITestSupport.keyedAnswer(to: request, of: keyed)
            }
            return (try testAnswer(to: url, fixtures: fixtures), 200)
        }
    }

    /// The USGS's service as the UI tests have it: the fixture's picture, over the very box asked for, which
    /// for the fixture session at a circuit is the one it was painted for.
    nonisolated private static func testAnswer(to url: URL, fixtures: URL?) throws -> Data {
        guard let fixtures else { throw AerialPhotoLookup.Failure.unreadable }
        switch url.lastPathComponent {
        case "query": return try Data(contentsOf: fixtures.appending(path: "query-year.json"))
        case "exportImage":
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let box = query?.first { $0.name == "bbox" }?.value?.split(separator: ",").map(String.init) ?? []
            let size = query?.first { $0.name == "size" }?.value?.split(separator: ",").map(String.init) ?? []
            guard box.count == 4, size.count == 2, let host = url.host() else {
                throw AerialPhotoLookup.Failure.unreadable
            }
            return Data(
                """
                {"href":"https://\(host)/circuit.png","width":\(size[0]),"height":\(size[1]),
                "extent":{"xmin":\(box[0]),"ymin":\(box[1]),"xmax":\(box[2]),"ymax":\(box[3])}}
                """.utf8)
        default: return try Data(contentsOf: fixtures.appending(path: "circuit.png"))
        }
    }
}

/// The circuits' aerial photos (#918): what is known of each, and the one way to get one, so that the
/// Logbook and Replay never ask for the same place twice.
@MainActor @Observable final class AerialPhotos {
    static let shared = AerialPhotos()

    enum Outcome {
        /// There is a photo that reaches these laps, new or as it was.
        case photo
        /// There is none of the place, or nobody to ask for one.
        case noPhoto
        /// Somebody else is already getting it. Not a fault, and nothing to give up for.
        case underWay
        /// Nothing was asked: no session could be read for where the laps ran.
        case noLaps
        /// Nothing was asked: the laps were not driven near the circuit, or ran too far from each other.
        case notThere
        /// There was no photo, and a publisher did not take the driver's key: neither a failure nor "none there".
        case refused
        case failed
    }

    /// What is kept for each circuit, by its key without a configuration.
    private(set) var records: [String: AerialPhotoRecord] = AerialPhotoStore.app.records()
    /// The circuits somebody is getting a photo of, from before their sessions are read for where the laps
    /// ran until the answer is kept.
    private(set) var underWay: Set<String> = []
    /// The logbook's new sessions are being gone through, one circuit at a time.
    @ObservationIgnored var isGoingThroughLogbook = false
    /// Circuits a request nobody pressed a button for has failed for: left until the next launch.
    @ObservationIgnored private(set) var failed: Set<String> = []
    /// Circuits the logbook's new sessions could not say the place of: passed over until the next launch.
    /// Replay, which has laps of its own, may still ask.
    @ObservationIgnored var passedOver: Set<String> = []

    /// Whether the app may ask by itself: Settings says so, there is somebody to ask with the keys there are, and
    /// it has not failed at `circuit` before.
    func mayAsk(about circuit: Circuit) -> Bool {
        UserDefaults.standard.value(for: Preferences.fetchAerialPhotos) && !failed.contains(circuit.id)
            && !AerialPhotoPlan.askable(at: circuit, keys: AerialPhotoKeys.shared.known).isEmpty
    }

    /// The key of `source` is another, or works now: what failed for want of it is no reason to leave a circuit.
    func keyChanged(of source: AerialPhotoSource) {
        failed = failed.filter { id in
            CircuitCatalog.circuit(id: id).map { !AerialPhotoSource.covering($0).contains(source) } ?? true
        }
    }

    /// Sees that `circuit` has a photo that reaches the space `laps` finds, asking for one when it has not.
    /// The circuit is taken before `laps` is run, which can read files for seconds, so nobody else begins on
    /// it meanwhile. `byHand` asks even where there was none lately. `through` is the newest of the logbook's
    /// sessions whose laps they are, when they are the logbook's.
    @discardableResult
    func get(
        _ circuit: Circuit, through: Date? = nil, byHand: Bool = false, laps: () async -> GeoBox?
    ) async -> Outcome {
        let record = records[circuit.id]
        let keys = AerialPhotoKeys.shared.known
        var sources = AerialPhotoPlan.sources(at: circuit, record: record, keys: keys, byHand: byHand)
        guard !sources.isEmpty else { return record?.hasPhoto == true ? .photo : .noPhoto }
        guard underWay.insert(circuit.id).inserted else { return .underWay }
        defer { underWay.remove(circuit.id) }
        guard let laps = await laps() else { return .noLaps }
        let box: GeoBox
        if let record, record.hasPhoto {
            if let wider = AerialPhotoLookup.wider(than: record.asked, for: laps, at: circuit) {
                box = wider
            } else {
                // It shows a part of the place, and somebody who may have the whole did not answer.
                sources = AerialPhotoPlan.sourcesForTheRest(at: circuit, record: record, keys: keys)
                box = record.asked
            }
            guard !sources.isEmpty else {
                if let through { try? AerialPhotoStore.app.noteSessions(through: through, for: circuit.id) }
                records[circuit.id] = AerialPhotoStore.app.record(for: circuit.id)
                return .photo
            }
        } else {
            guard let first = AerialPhotoLookup.box(for: laps, at: circuit) else { return .notThere }
            box = first
        }
        // Those that would be asked with a key that works are named too, for the record to say so.
        let others = AerialPhotoSource.covering(circuit).filter { !sources.contains($0) && $0.key != nil }
            .filter { keys.isMissing(for: $0) || keys.isRefused(for: $0) }
        let keysUsed = AerialPhotoKeys.shared.revisions
        do {
            let (store, answer) = (AerialPhotoKeys.shared.store, AerialPhotoService.answer)
            let (kept, read) = try await Task.detached(priority: .utility) { [sources] in
                // The keychain is read here, away from the main thread, and no key goes any further than this.
                let inHand = Dictionary(
                    uniqueKeysWithValues: sources.filter { $0.key != nil }.compactMap { source in
                        (try? store.key(for: source.id)).map { (source.id, $0) }
                    })
                let kept = try await AerialPhotoFetcher(store: .app, keys: inHand, load: answer)
                    .fetch(box, for: circuit.id, from: sources + others, sessionsThrough: through)
                return (kept, Array(inHand.keys))
            }.value
            records[circuit.id] = kept
            AerialPhotoKeys.shared.note(
                refused: kept.wantingKey ?? [], taken: kept.source, asked: read, with: keysUsed)
            failed.remove(circuit.id)
            if kept.picture != record?.picture { ReplayModel.shared.aerialPhotoChanged(at: circuit.id) }
            LogbookModel.shared.measureNewEdges()
            return kept.hasPhoto ? .photo : .noPhoto
        } catch let refusal as AerialPhotoFetcher.KeyRefused {
            AerialPhotoKeys.shared.note(
                refused: refusal.sources, taken: nil, asked: sources.map(\.id), with: keysUsed)
            records[circuit.id] = AerialPhotoStore.app.record(for: circuit.id) ?? records[circuit.id]
            return .refused
        } catch {
            if !byHand { failed.insert(circuit.id) }
            // One source may have said that it has none before another failed.
            records[circuit.id] = AerialPhotoStore.app.record(for: circuit.id) ?? records[circuit.id]
            return .failed
        }
    }
}
