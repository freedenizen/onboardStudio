import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import TelemetryKit
import Testing
import UniformTypeIdentifiers

@testable import MediaKit
@testable import ProjectModel

/// #942: photos from more than one source, in one piece or several. The services are invented and paint
/// each pixel by where it lies; nothing is sent.
@Suite("Aerial photos from the country's own service (#942)")
struct AerialPhotoSourcesFetchTests {
    static let box = GeoBox.degrees(4.54, 52.386, 4.543, 52.388)

    static func source(_ id: String, maximumPixels: Int = 4_000) -> AerialPhotoSource {
        AerialPhotoSource(
            id: id, place: id, publisher: id, credit: "© \(id) ({year})", page: "https://example.com/", country: "NL",
            area: .degrees(3, 50, 8, 54), endpoint: "https://\(id).example.com/wms",
            service: .webMap(version: .v111, layer: "photo"), maximumPixels: maximumPixels)
    }

    /// A picture whose pixels `colour` gives, by column and row from the top left.
    static func image(_ width: Int, _ height: Int, _ colour: (Int, Int) -> [UInt8]) throws -> CGImage {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height { for x in 0..<width { bytes += colour(x, y) + [255] } }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        return try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// The ground: redder to the east and greener to the north, from one side of the box to the other.
    static func ground(_ longitude: Double, _ latitude: Double) -> [UInt8] {
        let east = (longitude - box.west) / (box.east - box.west)
        let north = (latitude - box.south) / (box.north - box.south)
        return [UInt8(min(max(east, 0), 1) * 200), UInt8(min(max(north, 0), 1) * 200), 60]
    }

    /// What a WMS does with a `GetMap`: the box it is given at the size it is given. West of `border` it has
    /// no photo, and white there.
    static func answer(_ url: URL, border: Double = 0) throws -> Data {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        let edges = try #require(query["BBOX"]).split(separator: ",").compactMap { Double($0) }
        let (width, height) = (try #require(Int(query["WIDTH"] ?? "")), try #require(Int(query["HEIGHT"] ?? "")))
        try #require(edges.count == 4)
        return try png(
            image(width, height) { x, y in
                let longitude = edges[0] + (edges[2] - edges[0]) * (Double(x) + 0.5) / Double(width)
                let latitude = edges[3] - (edges[3] - edges[1]) * (Double(y) + 0.5) / Double(height)
                return longitude < border ? [255, 255, 255] : ground(longitude, latitude)
            })
    }

    /// Where an invented service's photos begin, or how it fails.
    enum Kind: Sendable { case from(Double), status(Int), message }

    /// The services by their host's first word.
    final class Services: Sendable {
        let asked = Mutex<[String]>([])
        let kinds: [String: Kind]

        init(_ kinds: [String: Kind]) { self.kinds = kinds }

        func fetcher(_ store: AerialPhotoStore) -> AerialPhotoFetcher {
            AerialPhotoFetcher(store: store, pause: .zero) { url in
                let name = url.host()?.split(separator: ".").first.map(String.init) ?? ""
                self.asked.withLock { $0.append(name) }
                switch self.kinds[name] {
                case .from(let border): return (try AerialPhotoSourcesFetchTests.answer(url, border: border), 200)
                case .status(let status): return (Data(), status)
                case .message, nil: return (Data("<ServiceException>No</ServiceException>".utf8), 200)
                }
            }
        }
    }

    static let everywhere = Kind.from(0)
    static let nowhere = Kind.from(180)

    // MARK: - Pieces

    /// Every pixel of the joined picture is the one its piece had there.
    @Test func piecesAreJoinedPixelForPixel() throws {
        let pieces = AerialPhotoLookup.pieces(of: Self.box, from: Self.source("a", maximumPixels: 150))
        let size = AerialPhotoLookup.pixelSize(of: Self.box)
        #expect(size.width == 553 && size.height == 368 && pieces.count == 12)
        /// A colour no other pixel near has.
        func colour(_ x: Int, _ y: Int) -> [UInt8] {
            [UInt8(x % 251), UInt8(y % 241), UInt8((x / 251 * 16 + y / 241) % 256)]
        }
        let parts = try pieces.map { piece in
            PictureParts.Part(
                piece: piece, image: try Self.image(piece.width, piece.height) { colour(piece.x + $0, piece.y + $1) })
        }
        let joined = try #require(PictureParts.join(parts))
        let pixels = try #require(PicturePixels(joined))
        try #require(pixels.width == size.width && pixels.height == size.height)
        var wrong = 0
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let at = (y * pixels.width + x) * 4
                if Array(pixels.bytes[at..<at + 3]) != colour(x, y) { wrong += 1 }
            }
        }
        #expect(wrong == 0)
        #expect(PictureParts.join([]) == nil)
    }

    /// The picture kept from pieces lies where the one asked for whole does.
    @Test func aPhotoInPiecesLiesWhereOneInOneDoes() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let services = Services(["whole": Self.everywhere, "parts": Self.everywhere])
            let whole = try await services.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source("whole")])
            let parts = try await services.fetcher(store).fetch(
                Self.box, for: "Q2", from: [Self.source("parts", maximumPixels: 150)])
            #expect(services.asked.withLock { $0 } == ["whole"] + Array(repeating: "parts", count: 12))
            #expect(whole.extent == Self.box && parts.extent == Self.box)
            #expect(parts.width == 553 && parts.height == 368 && whole.width == 553 && whole.height == 368)
            #expect(parts.picture?.hasSuffix(".jpg") == true && whole.picture?.hasSuffix(".png") == true)
            let one = try #require(store.photo(for: "Q1").flatMap { PicturePixels($0.background.image) })
            let many = try #require(store.photo(for: "Q2").flatMap { PicturePixels($0.background.image) })
            // The kept file is a JPEG, so near and not the same.
            let furthest = zip(one.bytes, many.bytes).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
            #expect(furthest <= 8)
        }
    }

    // MARK: - One source after another

    @Test func sourcesAreAskedInOrderUntilOneHasThePlace() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let services = Services(["a": Self.nowhere, "b": Self.everywhere, "c": Self.everywhere])
            let now = Date(timeIntervalSince1970: 1_781_395_200)
            try await services.fetcher(store).fetch(
                Self.box, for: "Q1", from: ["a", "b", "c"].map { Self.source($0) }, now: now)
            let record = try #require(store.record(for: "Q1"))
            #expect(record.hasPhoto && record.source == "b" && record.othersWithNone == nil && record.year == nil)
            #expect(services.asked.withLock { $0 } == ["a", "b"], "nobody is asked for more than is needed")
        }
    }

    /// At a border both have part of the place: the one with more of it is kept.
    @Test func thePictureThatShowsMostIsKept() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let services = Services(["a": .from(4.5426), "b": .from(4.5406), "c": .from(4.5414)])
            let sources = ["a", "b", "c"].map { Self.source($0) }
            let record = try await services.fetcher(store).fetch(Self.box, for: "Q1", from: sources)
            #expect(record.hasPhoto && record.source == "b" && services.asked.withLock { $0.count } == 3)
        }
    }

    /// A neighbour's service shows its own side of the border: a strip of the place is no photo of it.
    @Test func aStripAcrossTheBorderIsNoPhoto() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let record = try await Services(["a": .from(4.5426)]).fetcher(store).fetch(
                Self.box, for: "Q1", from: [Self.source("a")])
            #expect(!record.hasPhoto && !record.shouldAsk(Self.source("a")))
        }
    }

    @Test func aSourceThatFailsIsPassedOverForAWholePhotoAlone() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let sources = ["a", "b"].map { Self.source($0) }
            let whole = Services(["a": .status(404), "b": Self.everywhere])
            let kept = try await whole.fetcher(store).fetch(Self.box, for: "Q1", from: sources)
            #expect(kept.source == "b")
            // A part of the place is no photo while the one that did not answer may have it all.
            let part = Services(["a": .status(404), "b": .from(4.541)])
            await #expect(throws: AerialPhotoFetcher.Failure.answer(404)) {
                try await part.fetcher(store).fetch(Self.box, for: "Q2", from: sources)
            }
            #expect(store.record(for: "Q2") == nil)
            let message = Services(["a": .message])
            await #expect(throws: AerialPhotoLookup.Failure.unreadable) {
                try await message.fetcher(store).fetch(Self.box, for: "Q2", from: [sources[0]])
            }
        }
    }

    @Test func whoHadNoneIsRememberedForEachSource() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let sources = ["a", "b", "c"].map { Self.source($0) }
            let first = Date(timeIntervalSince1970: 1_781_395_200)
            // One of them fails: that the others have none still counts.
            let services = Services(["a": Self.nowhere, "b": Self.nowhere, "c": .status(404)])
            await #expect(throws: AerialPhotoFetcher.Failure.answer(404)) {
                try await services.fetcher(store).fetch(Self.box, for: "Q1", from: sources, now: first)
            }
            let some = try #require(store.record(for: "Q1"))
            #expect(!some.hasPhoto && sources.map { some.shouldAsk($0, now: first) } == [false, false, true])

            let later = first.addingTimeInterval(20 * 86_400)
            let none = Services(["c": Self.nowhere])
            try await none.fetcher(store).fetch(Self.box, for: "Q1", from: [sources[2]], now: later)
            let all = try #require(store.record(for: "Q1"))
            func due(_ day: Double) -> [Bool] {
                sources.map { all.shouldAsk($0, now: first.addingTimeInterval(day * 86_400)) }
            }
            #expect(
                due(29) == [false, false, false] && due(30) == [true, true, false] && due(50) == [true, true, true])
        }
    }

    /// Nothing better came: the photo there was is still the circuit's, whosever it is.
    @Test func aFailureLeavesThePhotoThereWas() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let sources = ["a", "b"].map { Self.source($0) }
            let kept = try await Services(["a": Self.everywhere]).fetcher(store).fetch(
                Self.box, for: "Q1", from: [sources[0]])
            let failing = Services(["a": Self.nowhere, "b": .status(404)])
            await #expect(throws: AerialPhotoFetcher.Failure.answer(404)) {
                try await failing.fetcher(store).fetch(Self.box, for: "Q1", from: sources)
            }
            #expect(store.record(for: "Q1") == kept && store.hasPicture(of: kept))
        }
    }

    // MARK: - What is kept

    /// A record and edges an earlier build wrote.
    @Test func whatWasKeptBeforeIsTheUSGSs() throws {
        let old = """
            {"asked":{"east":-121.74,"north":36.6,"south":36.57,"west":-121.77},"circuit":"Q1",
            "extent":{"east":-121.74,"north":36.6,"south":36.57,"west":-121.77},"fetched":803088000,"height":2400,
            "picture":"q1-0a1b2c3d.jpg","sessionsThrough":803080000,"source":"USGS NAIP","width":2600,"year":2022}
            """
        let record = try JSONDecoder().decode(AerialPhotoRecord.self, from: Data(old.utf8))
        #expect(record.hasPhoto && record.credit == "USGS NAIP, 2022" && record.othersWithNone == nil)
        #expect(AerialPhotoSource.named(record.source) == .usgs)
        // Written again it says what it said, and nothing more.
        let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? NSDictionary
        let before = try JSONSerialization.jsonObject(with: Data(old.utf8)) as? NSDictionary
        #expect(before != nil && again == before)

        let none = #"{"asked":{"east":1,"north":1,"south":0,"west":0},"circuit":"Q1","fetched":0,"source":"USGS NAIP"}"#
        let blank = try JSONDecoder().decode(AerialPhotoRecord.self, from: Data(none.utf8))
        let asked = Date(timeIntervalSinceReferenceDate: 0)
        #expect(!blank.shouldAsk(.usgs, now: asked.addingTimeInterval(86_400)))
        #expect(blank.shouldAsk(.netherlands, now: asked), "a source that has come since is asked at once")

        // Edges say in words what they were measured on, and are read as they were written.
        let around = stride(from: 0.0, to: 360, by: 5).map { degrees in
            GeoPoint(
                latitude: 36.58 + 0.001 * cos(degrees * .pi / 180),
                longitude: -121.75 + 0.001 * sin(degrees * .pi / 180))
        }
        let edges = TrackEdges(
            left: around, right: around, source: .init(kind: .aerialPhoto, detail: "USGS NAIP, 2022"),
            measured: Date(timeIntervalSince1970: 0))
        let read = try JSONDecoder().decode(TrackEdges.self, from: JSONEncoder().encode(edges))
        #expect(read.source == .init(kind: .aerialPhoto, detail: "USGS NAIP, 2022"))
    }

    @Test func theCreditIsTheSourcesOwn() {
        let now = Date(timeIntervalSince1970: 1_781_395_200)
        var record = AerialPhotoRecord(circuit: "Q1", asked: Self.box, source: "LGL-BW DOP20", fetched: now)
        #expect(record.credit == "LGL-BW (2026), dl-de/by-2-0, www.lgl-bw.de")
        record.source = "Some later build's"
        #expect(record.credit == "Some later build's")
    }
}
