import CoreGraphics
import Foundation
import RenderKit
import Synchronization
import Testing

@testable import MediaKit

/// #919: the Apple Maps pictures of saved projects are kept while they are in use. Every picture here is
/// invented and every folder the test's own; nothing is asked of Apple Maps.
@Suite("Map pictures kept (#919)")
struct MapSnapshotTests {
    static let today = Date(timeIntervalSince1970: 1_800_000_000)
    static func daysAgo(_ days: Double) -> Date { today.addingTimeInterval(-days * 24 * 60 * 60) }

    static let now: @Sendable () -> Date = { today }

    static func request(_ latitude: Double) -> MapBackgroundRequest {
        MapBackgroundRequest(
            minLatitude: latitude, maxLatitude: latitude + 0.01, minLongitude: 10, maxLongitude: 10.02,
            style: .satellite)
    }

    static func picture(for request: MapBackgroundRequest) throws -> MapBackground {
        let context = try #require(
            CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return MapBackground(
            request: request, image: try #require(context.makeImage()), centerPoint: CGPoint(x: 4, y: 3),
            pixelsPerDegreeLongitude: 400, pixelsPerDegreeLatitude: 800)
    }

    static func withStore(_ body: (MapSnapshotStore) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "maps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(MapSnapshotStore(directory: folder))
    }

    static func names(in store: MapSnapshotStore) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: store.directory.path).sorted()
    }

    @Test func aPictureUnusedForThirtyDaysGoesAndARecentOneStays() async throws {
        #expect(MapSnapshotStore.unusedAge == 30 * 24 * 60 * 60)
        try await Self.withStore { store in
            let (old, recent) = (Self.request(1), Self.request(2))
            try store.save(Self.picture(for: old), now: Self.daysAgo(31))
            try store.save(Self.picture(for: recent), now: Self.daysAgo(29))
            store.sweep(now: Self.today)
            #expect(store.load(old, now: Self.today) == nil)
            #expect(store.load(recent, now: Self.today) != nil)
            #expect(try Self.names(in: store).count == 2, "the old one's picture and record are both gone")
        }
    }

    @Test func usingAPictureKeepsItForThirtyDaysMore() async throws {
        try await Self.withStore { store in
            let request = Self.request(1)
            try store.save(Self.picture(for: request), now: Self.daysAgo(40))
            let loaded = try #require(store.load(request, now: Self.daysAgo(20)))
            #expect(loaded.centerPoint == CGPoint(x: 4, y: 3) && loaded.pixelsPerDegreeLatitude == 800)
            store.sweep(now: Self.today)
            #expect(store.load(request, now: Self.today) != nil)
        }
    }

    @Test func aFolderThatIsNotThereAndFilesOfOthersAreLeftAlone() async throws {
        try await Self.withStore { store in
            store.sweep(now: Self.today)
            #expect(!FileManager.default.fileExists(atPath: store.directory.path))

            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            let other = store.directory.appending(path: "notes.txt")
            try Data().write(to: other)
            try FileManager.default.setAttributes([.modificationDate: Self.daysAgo(90)], ofItemAtPath: other.path)
            store.sweep(now: Self.today)
            #expect(try Self.names(in: store) == ["notes.txt"])
        }
    }

    /// The first picture asked for in a launch sweeps, and one that has gone is fetched again and kept.
    @Test func aPictureThatHasGoneIsFetchedAgain() async throws {
        try await Self.withStore { store in
            let request = Self.request(1)
            try store.save(Self.picture(for: request), now: Self.daysAgo(31))
            let fetches = Mutex(0)
            let service = MapSnapshotService(store: store, now: Self.now) { request in
                fetches.withLock { $0 += 1 }
                return try Self.picture(for: request)
            }
            #expect(await service.background(for: request) != nil)
            #expect(await service.background(for: request) != nil)
            #expect(fetches.withLock { $0 } == 1, "the second comes from memory")
            #expect(store.load(request, now: Self.today) != nil)

            let nextLaunch = MapSnapshotService(store: store, now: Self.now) { _ in
                Issue.record("fetched a picture that is kept")
                throw MapSnapshotService.SnapshotError.noImage
            }
            #expect(await nextLaunch.background(for: request) != nil)
        }
    }

    /// With the UI tests' folder named, an invented picture comes back and is kept there.
    @Test func theUITestsGetAnInventedPicture() async throws {
        try await Self.withStore { store in
            let service = MapSnapshotService.forLaunch(environment: ["ONBOARD_TEST_MAPS_DIR": store.directory.path])
            let picture = try #require(await service.background(for: Self.request(1)))
            #expect(picture.image.width == 64)
            #expect(try Self.names(in: store).count == 2)
        }
    }
}
