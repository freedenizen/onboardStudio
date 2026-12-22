import CoreGraphics
import Foundation
import ProjectModel
import Synchronization
import Testing

@testable import MediaKit

/// #918: a circuit's aerial photo fetched, kept and read again. The answers are fixtures and the
/// picture invented; nothing is sent.
@Suite("Aerial photos kept (#918)")
struct AerialPhotoStoreTests {
    static func fixture(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Fixtures/.aerial/\(name)"))
    }

    static func box(north: Double = 36.59) throws -> GeoBox {
        try #require(GeoBox(west: -121.76, south: 36.58, east: -121.748, north: north))
    }

    /// A store in a folder of its own, taken away again after `body`.
    static func withStore(_ body: (AerialPhotoStore) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "aerial-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(AerialPhotoStore(directory: folder))
    }

    /// The service as fixtures, and what it was asked.
    final class Service: Sendable {
        let asked = Mutex<[URL]>([])
        let picture: String
        let failures: Mutex<[Int]>
        let yearStatus: Int

        init(picture: String = "aerial.png", failures: [Int] = [], yearStatus: Int = 200) {
            self.picture = picture
            self.failures = Mutex(failures)
            self.yearStatus = yearStatus
        }

        func answer(_ url: URL) throws -> AerialPhotoFetcher.Answer {
            asked.withLock { $0.append(url) }
            if let status = failures.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { return (Data(), status) }
            switch url.lastPathComponent {
            case "exportImage": return (try AerialPhotoStoreTests.fixture("export-image.json"), 200)
            case "query": return (try AerialPhotoStoreTests.fixture("query-year.json"), yearStatus)
            default: return (try AerialPhotoStoreTests.fixture(picture), 200)
            }
        }

        func fetcher(_ store: AerialPhotoStore) -> AerialPhotoFetcher {
            AerialPhotoFetcher(store: store, pause: .zero) { try self.answer($0) }
        }
    }

    @Test func aPhotoIsFetchedKeptAndReadAgain() async throws {
        try await Self.withStore { store in
            let service = Service()
            let added = Date(timeIntervalSince1970: 1_781_395_200.25)
            try await service.fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs], sessionsThrough: added)
            let record = try #require(store.record(for: "Q1"))
            #expect(record.hasPhoto && record.credit == "USGS NAIP, 2022" && record.sessionsThrough == added)
            #expect(try record.asked == Self.box())
            #expect(record.width == 480 && record.height == 480)
            // It lies where the service said, not where it was asked for.
            #expect(record.extent == GeoBox(west: -121.760006, south: 36.58, east: -121.747994, north: 36.59))
            let photo = try #require(store.photo(for: "Q1"))
            #expect(photo.background.image.width == 480)
            let northEast = photo.background.point(latitude: 36.59, longitude: -121.747994)
            #expect(abs(northEast.x - 480) < 0.001 && abs(northEast.y) < 0.001)
            #expect(store.records().keys.sorted() == ["Q1"] && store.photo(for: "Q2") == nil)
            #expect(service.asked.withLock { $0.count } == 3)
        }
    }

    @Test func aServersOwnErrorIsTriedOnceMore() async throws {
        try await Self.withStore { store in
            let once = Service(failures: [502])
            let record = try await once.fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs])
            #expect(record.hasPhoto)
            #expect(once.asked.withLock { $0.count } == 4)

            let twice = Service(failures: [502, 503])
            await #expect(throws: AerialPhotoFetcher.Failure.answer(503)) {
                try await twice.fetcher(store).fetch(try Self.box(), for: "Q2", from: [.usgs])
            }
            #expect(twice.asked.withLock { $0.count } == 2 && store.record(for: "Q2") == nil)

            let refused = Service(failures: [404])
            await #expect(throws: AerialPhotoFetcher.Failure.answer(404)) {
                try await refused.fetcher(store).fetch(try Self.box(), for: "Q2", from: [.usgs])
            }
            #expect(refused.asked.withLock { $0.count } == 1)
        }
    }

    @Test func aPhotoWhoseYearIsNotKnownIsKeptWithoutOne() async throws {
        try await Self.withStore { store in
            let record = try await Service(yearStatus: 404).fetcher(store).fetch(
                try Self.box(), for: "Q1", from: [.usgs])
            #expect(record.hasPhoto && record.year == nil && record.credit == "USGS NAIP")
        }
    }

    @Test func aBlankPictureIsNoPhotoFor30Days() async throws {
        try await Self.withStore { store in
            let now = Date(timeIntervalSince1970: 1_781_395_200)
            let service = Service(picture: "blank.png")
            try await service.fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs], now: now)
            let record = try #require(store.record(for: "Q1"))
            #expect(!record.hasPhoto && store.photo(for: "Q1") == nil)
            #expect(service.asked.withLock { $0.count } == 2, "no year is asked of nothing")
            #expect(!record.shouldAsk(.usgs, now: now.addingTimeInterval(29.9 * 86_400)))
            #expect(record.shouldAsk(.usgs, now: now.addingTimeInterval(30 * 86_400)))
            // Asked again, there is one.
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs])
            let later = try #require(store.record(for: "Q1"))
            #expect(later.hasPhoto && !later.shouldAsk(.usgs, now: .distantFuture))
        }
    }

    @Test func aWiderPhotoTakesThePlaceOfTheOneBefore() async throws {
        try await Self.withStore { store in
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs])
            let first = try #require(store.record(for: "Q1"))
            try await Service().fetcher(store).fetch(try Self.box(north: 36.6), for: "Q1", from: [.usgs])
            let second = try #require(store.record(for: "Q1"))
            #expect(try second.picture != first.picture && second.asked == Self.box(north: 36.6))
            #expect(!store.hasPicture(of: first) && store.hasPicture(of: second))
            let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
            #expect(files.count == 2, "one record and one picture: \(files)")
            // Nothing there for the wider box: the photo it had is still a photo of the place.
            try await Service(picture: "blank.png").fetcher(store).fetch(
                try Self.box(north: 36.61), for: "Q1", from: [.usgs])
            let kept = try #require(store.record(for: "Q1"))
            #expect(try kept.picture == second.picture && kept.asked == Self.box(north: 36.61))
        }
    }

    @Test func aPictureThatIsGoneIsNoPhoto() async throws {
        try await Self.withStore { store in
            let record = try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs])
            let picture = try #require(record.picture)
            try FileManager.default.removeItem(at: store.directory.appending(path: picture))
            #expect(!store.hasPicture(of: record) && store.photo(for: "Q1") == nil)
            // A record that names a file outside the folder does not reach it.
            var elsewhere = record
            elsewhere.picture = "../\(store.directory.lastPathComponent)/../../etc/hosts"
            #expect(!store.hasPicture(of: elsewhere))
        }
    }

    @Test func theSessionsHeldAgainstThePhotoAreNoted() async throws {
        try await Self.withStore { store in
            let first = Date(timeIntervalSince1970: 1_000_000)
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs], sessionsThrough: first)
            try store.noteSessions(through: first.addingTimeInterval(60), for: "Q1")
            #expect(store.record(for: "Q1")?.sessionsThrough == first.addingTimeInterval(60))
            try store.noteSessions(through: first, for: "Q1")
            #expect(store.record(for: "Q1")?.sessionsThrough == first.addingTimeInterval(60))
            #expect(store.photo(for: "Q1") != nil)
        }
    }

    /// Replay fetches without saying which sessions: those the photo before was held against still are, or
    /// the Logbook would read them all again.
    @Test func aPhotoFetchedForNoSessionKeepsTheOnesItHad() async throws {
        try await Self.withStore { store in
            let first = Date(timeIntervalSince1970: 1_000_000)
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs], sessionsThrough: first)
            try await Service().fetcher(store).fetch(try Self.box(north: 36.6), for: "Q1", from: [.usgs])
            #expect(store.record(for: "Q1")?.sessionsThrough == first)
            // An older session's does not take it back, a newer one's moves it on.
            let (older, newer) = (first.addingTimeInterval(-60), first.addingTimeInterval(60))
            try await Service().fetcher(store).fetch(
                try Self.box(north: 36.6), for: "Q1", from: [.usgs], sessionsThrough: older)
            #expect(store.record(for: "Q1")?.sessionsThrough == first)
            try await Service().fetcher(store).fetch(
                try Self.box(north: 36.6), for: "Q1", from: [.usgs], sessionsThrough: newer)
            #expect(store.record(for: "Q1")?.sessionsThrough == newer)
            // A photo of less than those sessions were held against says nothing of them.
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs])
            let narrower = try #require(store.record(for: "Q1"))
            #expect(narrower.hasPhoto && narrower.sessionsThrough == nil)
        }
    }

    @Test func aRecordWithoutItsPhotoVouchesForNoSession() async throws {
        try await Self.withStore { store in
            let first = Date(timeIntervalSince1970: 1_000_000)
            let blank = Service(picture: "blank.png")
            try await blank.fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs], sessionsThrough: first)
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q1", from: [.usgs])
            let found = try #require(store.record(for: "Q1"))
            #expect(found.hasPhoto && found.sessionsThrough == nil)

            let record = try await Service().fetcher(store).fetch(
                try Self.box(), for: "Q2", from: [.usgs], sessionsThrough: first)
            let picture = try #require(record.picture)
            try FileManager.default.removeItem(at: store.directory.appending(path: picture))
            try await Service().fetcher(store).fetch(try Self.box(), for: "Q2", from: [.usgs])
            #expect(store.record(for: "Q2")?.sessionsThrough == nil)
        }
    }

    @Test func pixelsAreReadTopRowFirst() throws {
        let image = try #require(AerialPhotoStore.image(from: try Self.fixture("aerial.png")))
        let pixels = try #require(PicturePixels(image))
        #expect(pixels.width == 480 && pixels.height == 480 && pixels.opaqueCount == 480 * 480)
        func pixel(_ x: Int, _ y: Int) -> [UInt8] {
            let start = (y * pixels.width + x) * 4
            return Array(pixels.bytes[start..<start + 4])
        }
        #expect(pixel(470, 5) == [210, 40, 30, 255] && pixel(5, 5) == [40, 70, 200, 255])
        #expect(pixel(470, 470) == [230, 200, 40, 255] && pixel(5, 470) == [245, 245, 245, 255])
        let small = try #require(PicturePixels(image, maximumSide: 100))
        #expect(small.width == 100 && small.height == 100 && small.bytes.count == 40_000)
        let blank = try #require(AerialPhotoStore.image(from: try Self.fixture("blank.png")))
        #expect(PicturePixels(blank)?.opaqueCount == 0)
    }
}
