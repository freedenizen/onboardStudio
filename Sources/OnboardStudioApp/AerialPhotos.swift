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
    /// Keeps no cookies and no copy of the answers: the photo has a folder of its own.
    private static let session = URLSession(configuration: .ephemeral)

    /// Keeps a request at the computer it was meant for: a service that sends it on to another would have the
    /// box go somewhere the user guide does not name. The answer is then the redirection, which is a failure.
    private final class SameHost: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            let isSame = request.url?.scheme == "https" && request.url?.host() == task.originalRequest?.url?.host()
            return isSame ? request : nil
        }
    }

    static var fetcher: AerialPhotoFetcher {
        guard UITestSupport.isActive else {
            return AerialPhotoFetcher(store: .app) { url in
                let (data, response) = try await session.data(
                    for: URLRequest(url: url, timeoutInterval: 30), delegate: SameHost())
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
        }
        let fixtures = UITestSupport.fixtures?.appending(path: ".aerial")
        return AerialPhotoFetcher(store: .app) { url in (try testAnswer(to: url, fixtures: fixtures), 200) }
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

    /// Whether the app may ask by itself: Settings says so, and it has not failed at `circuit` before.
    func mayAsk(about circuit: Circuit) -> Bool {
        UserDefaults.standard.value(for: Preferences.fetchAerialPhotos) && !failed.contains(circuit.id)
            && !AerialPhotoSource.covering(circuit).isEmpty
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
        let sources = AerialPhotoPlan.sources(at: circuit, record: record, byHand: byHand)
        guard !sources.isEmpty else { return record?.hasPhoto == true ? .photo : .noPhoto }
        guard underWay.insert(circuit.id).inserted else { return .underWay }
        defer { underWay.remove(circuit.id) }
        guard let laps = await laps() else { return .noLaps }
        let box: GeoBox
        if let record, record.hasPhoto {
            guard let wider = AerialPhotoLookup.wider(than: record.asked, for: laps, at: circuit) else {
                if let through { try? AerialPhotoStore.app.noteSessions(through: through, for: circuit.id) }
                records[circuit.id] = AerialPhotoStore.app.record(for: circuit.id)
                return .photo
            }
            box = wider
        } else {
            guard let first = AerialPhotoLookup.box(for: laps, at: circuit) else { return .notThere }
            box = first
        }
        do {
            let fetcher = AerialPhotoService.fetcher
            let kept = try await Task.detached(priority: .utility) {
                try await fetcher.fetch(box, for: circuit.id, from: sources, sessionsThrough: through)
            }.value
            records[circuit.id] = kept
            failed.remove(circuit.id)
            ReplayModel.shared.aerialPhotoChanged(at: circuit.id)
            LogbookModel.shared.measureNewEdges()
            return kept.hasPhoto ? .photo : .noPhoto
        } catch {
            if !byHand { failed.insert(circuit.id) }
            // One source may have said that it has none before another failed.
            records[circuit.id] = AerialPhotoStore.app.record(for: circuit.id) ?? records[circuit.id]
            return .failed
        }
    }
}
