import CoreGraphics
import Foundation
import MapKit
import RenderKit

/// Gets the Apple Maps picture behind a track map saved with one (#919), with `MKMapSnapshotter`. New
/// track maps offer none. A picture is kept on disk by `MapSnapshotStore` while it is in use, and
/// fetched again when a saved project needs one that has gone.
public actor MapSnapshotService {
    public typealias Fetch = @Sendable (MapBackgroundRequest) async throws -> MapBackground

    /// The one the app and the CLI use.
    public static let shared = forLaunch()
    static let snapshotSize = 1024

    private let store: MapSnapshotStore
    private let fetch: Fetch
    private let now: @Sendable () -> Date
    private var memory: [MapBackgroundRequest: MapBackground] = [:]
    private var hasSwept = false

    init(store: MapSnapshotStore, now: @escaping @Sendable () -> Date = { Date() }, fetch: @escaping Fetch) {
        self.store = store
        self.now = now
        self.fetch = fetch
    }

    /// `ONBOARD_TEST_MAPS_DIR`: a folder of the UI tests' own for the pictures. With it nothing is asked
    /// of Apple Maps: a plain invented picture comes back.
    static func forLaunch(environment: [String: String] = ProcessInfo.processInfo.environment) -> MapSnapshotService {
        guard let folder = environment["ONBOARD_TEST_MAPS_DIR"] else {
            return MapSnapshotService(store: MapSnapshotStore(), fetch: snapshot)
        }
        let store = MapSnapshotStore(directory: URL(fileURLWithPath: folder, isDirectory: true))
        return MapSnapshotService(store: store, fetch: invented)
    }

    /// The background for `request`, from memory, disk, or Apple Maps; `nil` when offline.
    public func background(for request: MapBackgroundRequest) async -> MapBackground? {
        sweepOnce()
        if let cached = memory[request] { return cached }
        if let stored = store.load(request, now: now()) {
            memory[request] = stored
            return stored
        }
        guard let fetched = try? await fetch(request) else { return nil }
        memory[request] = fetched
        try? store.save(fetched, now: now())
        return fetched
    }

    /// Deletes the pictures no project has used for a while, the first time it is called in a launch.
    /// The app calls it as it starts, so that they go even when no project with one is opened again.
    public func sweepOnce() {
        guard !hasSwept else { return }
        hasSwept = true
        store.sweep(now: now())
    }

    // MARK: - Apple Maps

    private static func snapshot(_ request: MapBackgroundRequest) async throws -> MapBackground {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: request.centerLatitude, longitude: request.centerLongitude),
            span: MKCoordinateSpan(
                latitudeDelta: request.maxLatitude - request.minLatitude,
                longitudeDelta: request.maxLongitude - request.minLongitude))
        options.size = CGSize(width: snapshotSize, height: snapshotSize)
        options.preferredConfiguration =
            switch request.style {
            case .satellite: MKImageryMapConfiguration()
            case .hybrid: MKHybridMapConfiguration()
            case .none, .standard: MKStandardMapConfiguration()
            }
        options.showsBuildings = false
        let snapshot = try await MKMapSnapshotter(options: options).start()
        guard let image = snapshot.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw SnapshotError.noImage
        }
        let pointScale = Double(image.width) / snapshot.image.size.width
        let centre = CLLocationCoordinate2D(latitude: request.centerLatitude, longitude: request.centerLongitude)
        let north = CLLocationCoordinate2D(latitude: request.centerLatitude + 0.001, longitude: request.centerLongitude)
        let east = CLLocationCoordinate2D(latitude: request.centerLatitude, longitude: request.centerLongitude + 0.001)
        var centrePoint = snapshot.point(for: centre)
        var northPoint = snapshot.point(for: north)
        var eastPoint = snapshot.point(for: east)
        // AppKit snapshots report points with a bottom-left origin; normalise to top-left.
        if northPoint.y > centrePoint.y {
            let height = snapshot.image.size.height
            centrePoint.y = height - centrePoint.y
            northPoint.y = height - northPoint.y
            eastPoint.y = height - eastPoint.y
        }
        return MapBackground(
            request: request, image: image,
            centerPoint: CGPoint(x: centrePoint.x * pointScale, y: centrePoint.y * pointScale),
            pixelsPerDegreeLongitude: (eastPoint.x - centrePoint.x) * pointScale / 0.001,
            pixelsPerDegreeLatitude: (centrePoint.y - northPoint.y) * pointScale / 0.001)
    }

    /// What the UI tests get in place of a picture from Apple Maps: one colour, over the area asked for.
    private static func invented(_ request: MapBackgroundRequest) throws -> MapBackground {
        let side = 64
        guard
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw SnapshotError.noImage }
        context.setFillColor(red: 0.55, green: 0.75, blue: 0.45, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        guard let image = context.makeImage() else { throw SnapshotError.noImage }
        return MapBackground(
            request: request, image: image, centerPoint: CGPoint(x: side / 2, y: side / 2),
            pixelsPerDegreeLongitude: Double(side) / (request.maxLongitude - request.minLongitude),
            pixelsPerDegreeLatitude: Double(side) / (request.maxLatitude - request.minLatitude))
    }

    enum SnapshotError: Error {
        case noImage
    }
}
