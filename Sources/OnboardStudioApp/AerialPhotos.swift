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

/// The request for a circuit's aerial photo (#918), to the US Geological Survey. Under UI tests nothing
/// is sent: an invented picture comes back.
enum AerialPhotoService {
    /// Keeps no cookies and no copy of the answers: the photo has a folder of its own.
    private static let session = URLSession(configuration: .ephemeral)

    static var fetcher: AerialPhotoFetcher {
        guard UITestSupport.isActive else {
            return AerialPhotoFetcher(store: .app) { url in
                let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 30))
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
        }
        let fixtures = UITestSupport.fixtures?.appending(path: ".aerial")
        return AerialPhotoFetcher(store: .app) { url in (try testAnswer(to: url, fixtures: fixtures), 200) }
    }

    /// The service as the UI tests have it: the fixture's picture, over the very box asked for.
    nonisolated private static func testAnswer(to url: URL, fixtures: URL?) throws -> Data {
        guard let fixtures else { throw AerialPhotoLookup.Failure.unreadable }
        switch url.lastPathComponent {
        case "query": return try Data(contentsOf: fixtures.appending(path: "query-year.json"))
        case "exportImage":
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let box = query?.first { $0.name == "bbox" }?.value?.split(separator: ",").map(String.init) ?? []
            guard box.count == 4, let host = url.host() else { throw AerialPhotoLookup.Failure.unreadable }
            return Data(
                """
                {"href":"https://\(host)/aerial.png","width":480,"height":480,
                "extent":{"xmin":\(box[0]),"ymin":\(box[1]),"xmax":\(box[2]),"ymax":\(box[3])}}
                """.utf8)
        default: return try Data(contentsOf: fixtures.appending(path: "aerial.png"))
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
        /// The service has none of the place.
        case noPhoto
        /// Nothing was asked: another request for it is under way, or the laps are not at the circuit.
        case notAsked
        case failed
    }

    /// What is kept for each circuit, by its key without a configuration.
    private(set) var records: [String: AerialPhotoRecord] = AerialPhotoStore.app.records()
    private(set) var fetching: Set<String> = []
    /// The logbook's new sessions are being gone through, one circuit at a time.
    @ObservationIgnored var isGoingThroughLogbook = false
    /// Circuits a request nobody pressed a button for has failed for: left until the next launch.
    @ObservationIgnored private(set) var failed: Set<String> = []

    /// Whether the app may ask by itself: Settings says so, and it has not failed at `circuit` before.
    func mayAsk(about circuit: Circuit) -> Bool {
        UserDefaults.standard.value(for: Preferences.fetchAerialPhotos) && !failed.contains(circuit.id)
    }

    /// Sees that `circuit` has a photo that reaches `laps`, asking for one when it has not. `byHand` asks
    /// even where there was none lately. `through` is the newest of the sessions whose laps they are.
    @discardableResult
    func get(_ circuit: Circuit, for laps: GeoBox, through: Date? = nil, byHand: Bool = false) async -> Outcome {
        guard !fetching.contains(circuit.id) else { return .notAsked }
        let record = records[circuit.id]
        if let record, !record.hasPhoto, !byHand, !record.shouldAskAgain() { return .noPhoto }
        let box: GeoBox
        if let record, record.hasPhoto {
            guard let wider = AerialPhotoLookup.wider(than: record.asked, for: laps, at: circuit) else {
                if let through { try? AerialPhotoStore.app.noteSessions(through: through, for: circuit.id) }
                records[circuit.id] = AerialPhotoStore.app.record(for: circuit.id)
                return .photo
            }
            box = wider
        } else {
            guard let first = AerialPhotoLookup.box(for: laps, at: circuit) else { return .notAsked }
            box = first
        }
        fetching.insert(circuit.id)
        defer { fetching.remove(circuit.id) }
        do {
            let fetcher = AerialPhotoService.fetcher
            let kept = try await Task.detached(priority: .utility) {
                try await fetcher.fetch(box, for: circuit.id, sessionsThrough: through)
            }.value
            records[circuit.id] = kept
            failed.remove(circuit.id)
            ReplayModel.shared.aerialPhotoChanged(at: circuit.id)
            return kept.hasPhoto ? .photo : .noPhoto
        } catch {
            if !byHand { failed.insert(circuit.id) }
            return .failed
        }
    }

    /// Nothing more to try for `circuit` until the next launch: its sessions do not say where it is.
    func giveUp(on circuit: Circuit) { failed.insert(circuit.id) }
}
