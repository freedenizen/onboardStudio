import CoreGraphics
import Foundation
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: a photo made of Web Mercator tiles. The services are invented and paint each pixel by where it lies;
/// nothing is sent.
@Suite("Aerial photos made of tiles (#942)")
struct AerialPhotoTilesFetchTests {
    typealias Sources = AerialPhotoSourcesFetchTests

    /// Three tiles or so across, the first of them for the most part outside.
    static let box = GeoBox.degrees(4.54, 52.386, 4.547, 52.391)
    static let tiles = AerialPhotoTiles(order: .columnFirst, ending: "png", zooms: 10...18)

    static func source(_ id: String = "tiles", in tiles: AerialPhotoTiles = tiles) -> AerialPhotoSource {
        AerialPhotoSource(
            id: id, place: id, publisher: id, credit: "© \(id)", page: "https://example.com/", country: "NL",
            area: .degrees(3, 50, 8, 54), endpoint: "https://\(id).example.com/xyz", service: .tiles(tiles),
            maximumPixels: 4_000)
    }

    /// The ground: redder to the east and greener to the north, from one side of the box to the other.
    static func ground(_ longitude: Double, _ latitude: Double) -> [UInt8] {
        let east = (longitude - box.west) / (box.east - box.west)
        let north = (latitude - box.south) / (box.north - box.south)
        return [UInt8(min(max(east, 0), 1) * 200), UInt8(min(max(north, 0), 1) * 200), 60]
    }

    /// Where a pixel's middle lies, by the inverse of the projection written out apart from the app's.
    static func place(_ zoom: Int, _ column: Double, _ row: Double) -> (longitude: Double, latitude: Double) {
        let count = pow(2, Double(zoom))
        let up = Double.pi * (1 - 2 * row / count)
        return (column / count * 360 - 180, (2 * atan(exp(up)) - .pi / 2) * 180 / .pi)
    }

    static func tile(_ zoom: Int, _ column: Int, _ row: Int, _ colour: (Double, Double) -> [UInt8]) throws -> CGImage {
        try Sources.image(256, 256) { x, y in
            let (longitude, latitude) = place(
                zoom, Double(column) + (Double(x) + 0.5) / 256, Double(row) + (Double(y) + 0.5) / 256)
            return colour(longitude, latitude)
        }
    }

    /// The zoom, column and row in an address.
    static func numbers(_ url: URL) throws -> [Int] {
        let numbers = url.deletingPathExtension().pathComponents.suffix(3).compactMap { Int($0) }
        try #require(numbers.count == 3)
        return numbers
    }

    /// A service of tiles, but for what `other` says, and what it was asked.
    final class Service: Sendable {
        let asked = Mutex<[URL]>([])
        /// How many are being answered, and the most there have been.
        let busy = Mutex((now: 0, most: 0))
        let order: AerialPhotoTiles.Order
        let other: @Sendable (URL, Int) async throws -> AerialPhotoFetcher.Answer?

        /// `other` is given the address and how many times it has been asked for.
        init(
            _ order: AerialPhotoTiles.Order = .columnFirst,
            _ other: @escaping @Sendable (URL, Int) async throws -> AerialPhotoFetcher.Answer? = { _, _ in nil }
        ) {
            self.order = order
            self.other = other
        }

        func fetcher(_ store: AerialPhotoStore) -> AerialPhotoFetcher {
            AerialPhotoFetcher(store: store, pause: .zero) { url in
                let times = self.asked.withLock { asked in
                    asked.append(url)
                    return asked.count { $0 == url }
                }
                self.busy.withLock { $0 = ($0.now + 1, max($0.most, $0.now + 1)) }
                defer { self.busy.withLock { $0.now -= 1 } }
                await Task.yield()
                if let other = try await self.other(url, times) { return other }
                let at = try AerialPhotoTilesFetchTests.numbers(url)
                let (column, row) = self.order == .columnFirst ? (at[1], at[2]) : (at[2], at[1])
                let tile = try AerialPhotoTilesFetchTests.tile(at[0], column, row, AerialPhotoTilesFetchTests.ground)
                return (try Sources.png(tile), 200)
            }
        }
    }

    static func grid() -> AerialPhotoTileGrid { AerialPhotoTileGrid(covering: Self.box, of: tiles) }

    /// How far the picture kept is from the ground at its worst, of 255, where `counts` says to look.
    static func furthest(
        _ store: AerialPhotoStore, _ record: AerialPhotoRecord,
        where counts: (Double, Double) -> Bool = { _, _ in true }
    ) throws -> Int {
        let photo = try #require(store.photo(for: record.circuit))
        let pixels = try #require(PicturePixels(photo.background.image))
        let box = try #require(record.extent)
        var furthest = 0
        for y in 0..<pixels.height {
            for x in 0..<pixels.width {
                let longitude = box.west + (box.east - box.west) * (Double(x) + 0.5) / Double(pixels.width)
                let latitude = box.north - (box.north - box.south) * (Double(y) + 0.5) / Double(pixels.height)
                guard counts(longitude, latitude) else { continue }
                let ground = ground(longitude, latitude)
                let at = (y * pixels.width + x) * 4
                for colour in 0..<3 {
                    furthest = max(furthest, abs(Int(pixels.bytes[at + colour]) - Int(ground[colour])))
                }
            }
        }
        return furthest
    }

    // MARK: - Where a place comes out

    /// Lines across the ground, over the tallest box a circuit may have, each on the row its latitude is. Rows laid
    /// out evenly between the box's sides, as they are in the tiles, would put the middle one two pixels off.
    @Test(arguments: [0.05, 35.0, 60.0])
    func aLatitudeComesOutOnItsOwnRow(latitude: Double) throws {
        let box = try #require(GeoBox(west: 15, south: latitude, east: 15.002, north: latitude + 0.13))
        let size = AerialPhotoLookup.pixelSize(of: box)
        try #require(size.height == 4_000)
        let grid = AerialPhotoTileGrid(covering: box, of: Self.tiles)
        let step = (box.north - box.south) / Double(size.height)
        for share in [0.1, 0.5, 0.9] {
            let line = box.south + (box.north - box.south) * share
            // Light to the north of the line and dark to the south, from one to the other in eight rows.
            let parts = try grid.tiles.map { tile in
                PictureParts.Part(
                    piece: tile.piece,
                    image: try Self.tile(grid.zoom, tile.column, tile.row) { _, latitude in
                        let light = UInt8(min(max((latitude - line) / step / 8 + 0.5, 0), 1) * 200)
                        return [light, light, light]
                    })
            }
            let picture = try #require(TilePicture.picture(of: box, from: parts, on: grid))
            let pixels = try #require(PicturePixels(picture))
            try #require(pixels.width == size.width && pixels.height == size.height)
            // How many rows of light there are, counting those between as parts of one.
            let middle = pixels.width / 2
            let light = (0..<pixels.height).reduce(0.0) {
                $0 + Double(pixels.bytes[($1 * pixels.width + middle) * 4]) / 200
            }
            let expected = (box.north - line) / step
            #expect(abs(light - expected) < 0.1, "\(light) of \(expected) at \(latitude)")
        }
    }

    /// And a longitude on its own column.
    @Test func aLongitudeComesOutOnItsOwnColumn() throws {
        let grid = Self.grid()
        let size = AerialPhotoLookup.pixelSize(of: Self.box)
        let step = (Self.box.east - Self.box.west) / Double(size.width)
        let line = Self.box.west + step * 200.25
        let parts = try grid.tiles.map { tile in
            PictureParts.Part(
                piece: tile.piece,
                image: try Self.tile(grid.zoom, tile.column, tile.row) { longitude, _ in
                    let light = UInt8(min(max((line - longitude) / step / 8 + 0.5, 0), 1) * 200)
                    return [light, light, light]
                })
        }
        let picture = try #require(TilePicture.picture(of: Self.box, from: parts, on: grid))
        let pixels = try #require(PicturePixels(picture))
        let row = pixels.height / 2 * pixels.width
        let light = (0..<pixels.width).reduce(0.0) { $0 + Double(pixels.bytes[(row + $1) * 4]) / 200 }
        #expect(abs(light - 200.25) < 0.1, "\(light)")
    }

    @Test func aPhotoOfTilesIsLikeAnyOther() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let service = Service()
            let record = try await service.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source()])
            // The box, and the size a map service's photo of it has.
            #expect(record.extent == Self.box && record.width == 1_290 && record.height == 921)
            #expect(record.source == "tiles" && record.unanswered == nil && record.year == nil)
            #expect(try Self.furthest(store, record) <= 8)
            // Every tile once, a few at a time.
            let asked = service.asked.withLock { $0 }
            #expect(asked.count == Self.grid().tiles.count && Set(asked).count == asked.count)
            #expect(service.busy.withLock { $0.most } <= AerialPhotoFetcher.tilesAtOnce)
            #expect(asked.allSatisfy { $0.host() == "tiles.example.com" && $0.query() == nil })
        }
    }

    /// A service that has the row before the column, with every tile where it belongs and none turned.
    @Test func aServiceWithTheRowFirstGivesTheSamePhoto() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let service = Service(.rowFirst)
            let source = Self.source(in: .init(order: .rowFirst, ending: "png", zooms: 10...18))
            let record = try await service.fetcher(store).fetch(Self.box, for: "Q1", from: [source])
            #expect(record.width == 1_290 && record.height == 921)
            #expect(try Self.furthest(store, record) <= 8)
            let numbers = try service.asked.withLock { $0 }.map(Self.numbers)
            #expect(Set(numbers) == Set(Self.grid().tiles.map { [Self.grid().zoom, $0.row, $0.column] }))
        }
    }
}

// MARK: - Zooms a service has not got everywhere

extension AerialPhotoTilesFetchTests {
    @Test func aPlaceWithNoTilesAtTheZoomChosenHasThoseOfACoarserOne() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let chosen = Self.grid()
            for (circuit, steps) in [("Q1", 1), ("Q2", 2)] {
                let service = Service { url, _ in
                    try Self.numbers(url)[0] > chosen.zoom - steps ? (Data(), 404) : nil
                }
                let record = try await service.fetcher(store).fetch(Self.box, for: circuit, from: [Self.source()])
                // Of its own size, which is half as many pixels a side each time, over the same box.
                let coarser = AerialPhotoTileGrid(covering: Self.box, of: Self.tiles, finest: chosen.zoom - steps)
                #expect(record.hasPhoto && record.extent == Self.box && record.source == "tiles")
                #expect(record.width == coarser.pictureWidth && record.height == coarser.pictureHeight)
                #expect(try #require(record.width) < 1_290 * 3 / 4 / steps)
                #expect(try Self.furthest(store, record) <= 8)
                let zooms = try service.asked.withLock { $0 }.map { try Self.numbers($0)[0] }
                #expect(Set(zooms) == Set(chosen.zoom - steps...chosen.zoom))
            }
        }
    }

    /// Nor when a few are there, which are no photo of the place.
    @Test func aFewTilesAreNotKeptBeforeACoarserPhoto() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let (chosen, one) = (Self.grid().zoom, try Self.middle())
            let service = Service { url, _ in
                try Self.numbers(url)[0] == chosen && !Self.isTile(url, one) ? (Data(), 404) : nil
            }
            let record = try await service.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source()])
            #expect(try record.hasPhoto && Self.furthest(store, record) <= 8)
        }
    }

    @Test func aPlaceHasNoPhotoAfterThreeZoomsAndNotAfterOne() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            func zooms(_ tiles: AerialPhotoTiles, _ circuit: String) async throws -> [Int] {
                let service = Service { _, _ in (Data(), 404) }
                let source = Self.source(in: tiles)
                let record = try await service.fetcher(store).fetch(Self.box, for: circuit, from: [source])
                #expect(!record.hasPhoto && record.hadNone(source) && record.unanswered == nil)
                let asked = try service.asked.withLock { $0 }.map { try Self.numbers($0)[0] }
                return Array(Set(asked)).sorted()
            }
            let chosen = Self.grid().zoom
            let three = try await zooms(Self.tiles, "Q1")
            #expect(three == [chosen - 2, chosen - 1, chosen])
            // No further out than the service goes.
            let deep = AerialPhotoTiles(order: .columnFirst, ending: "png", zooms: chosen - 1...18)
            let two = try await zooms(deep, "Q2")
            #expect(two == [chosen - 1, chosen])
        }
    }
}

// MARK: - Tiles that do not come

extension AerialPhotoTilesFetchTests {
    /// The one tile most in the middle of the box.
    static func middle() throws -> AerialPhotoTileGrid.Tile {
        let centre = Self.box.centre
        return try #require(
            grid().tiles.first { tile in
                let box = tile.piece.box
                return box.west <= centre.longitude && box.east > centre.longitude && box.south <= centre.latitude
                    && box.north > centre.latitude
            })
    }

    static func isTile(_ url: URL, _ tile: AerialPhotoTileGrid.Tile) throws -> Bool {
        try numbers(url).suffix(2) == [tile.column, tile.row]
    }

    @Test func aTileThereIsNotIsGroundWithNoPhoto() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let missing = try Self.middle()
            let service = Service { url, _ in try Self.isTile(url, missing) ? (Data(), 404) : nil }
            let record = try await service.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source()])
            #expect(record.hasPhoto && record.unanswered == nil)
            #expect(service.asked.withLock { $0.count } == Self.grid().tiles.count, "it is not asked for again")
            // White there, and the ground a little way off it.
            let hole = missing.piece.box
            let edge = 0.00005
            let around = try Self.furthest(store, record) { longitude, latitude in
                longitude < hole.west - edge || longitude > hole.east + edge || latitude < hole.south - edge
                    || latitude > hole.north + edge
            }
            #expect(around <= 8)
            let image = try #require(store.photo(for: "Q1")).background.image
            let pixels = try #require(PicturePixels(image))
            let middle = (pixels.height / 2 * pixels.width + pixels.width / 2) * 4
            #expect(pixels.bytes[middle..<middle + 3].allSatisfy { $0 >= 254 })
        }
    }

    /// Past the edge of what a service covers its tiles are missing: that counts as a border does.
    @Test func tilesThatAreNotThereCountAgainstShowingTheWholePlace() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let columns = Set(Self.grid().tiles.map(\.column)).sorted()
            func service(from first: Int) -> Service {
                Service { url, _ in try Self.numbers(url)[1] < first ? (Data(), 404) : nil }
            }
            let sources = [Self.source(), Sources.source("next")]
            let next = Sources.Services(["next": Sources.everywhere])
            // Nothing at all, and the next source is asked.
            let nothing = service(from: columns[columns.count - 1] + 1)
            let none = try await nothing.fetcher(store).fetch(Self.box, for: "Q1", from: [sources[0]])
            #expect(!none.hasPhoto && none.hadNone(sources[0]) && none.unanswered == nil)
            // Three fifths of it: kept when nobody has more, and the next source is preferred when it has the whole.
            let most = service(from: columns[2])
            let part = try await most.fetcher(store).fetch(Self.box, for: "Q2", from: [sources[0]])
            #expect(part.hasPhoto && part.source == "tiles")
            let load = most.fetcher(store).load
            let other = next.fetcher(store).load
            let both = AerialPhotoFetcher(store: store, pause: .zero) { url in
                url.host() == "next.example.com"
                    ? try await other(URLRequest(url: url)) : try await load(URLRequest(url: url))
            }
            #expect(try await both.fetch(Self.box, for: "Q3", from: sources).source == "next")
        }
    }

    /// Of so many one may be lost on the way: it is asked for again, whatever went wrong.
    @Test func aTileThatFailsOnceIsAskedForAgain() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let failing = try Self.middle()
            func service(_ first: @escaping @Sendable () throws -> AerialPhotoFetcher.Answer) -> Service {
                Service { url, times in try Self.isTile(url, failing) && times == 1 ? first() : nil }
            }
            let services = [
                service { throw URLError(.timedOut) }, service { throw URLError(.networkConnectionLost) },
                service { (Data(), 429) }, service { (Data("Half a pict".utf8), 200) },
            ]
            for service in services {
                let record = try await service.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source()])
                #expect(try record.hasPhoto && Self.furthest(store, record) <= 8)
                #expect(service.asked.withLock { $0.count } == Self.grid().tiles.count + 1)
            }
        }
    }

    /// Twice is the source not answering. The others under way are given up and the rest never asked for.
    @Test func aTileThatTimesOutTwiceStopsTheRest() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let first = try #require(Self.grid().tiles.first)
            try #require(Self.grid().tiles.count > AerialPhotoFetcher.tilesAtOnce)
            let service = Service { url, _ in
                if try Self.isTile(url, first) { throw URLError(.timedOut) }
                // Under way until it is given up.
                try await Task.sleep(for: .seconds(600))
                return nil
            }
            await #expect(throws: URLError(.timedOut)) {
                try await service.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source()])
            }
            let asked = service.asked.withLock { $0 }
            #expect(try asked.count { try Self.isTile($0, first) } == 2)
            #expect(asked.count <= AerialPhotoFetcher.tilesAtOnce + 1, "\(asked.count)")
            #expect(store.record(for: "Q1") == nil)
        }
    }

    /// An error of the service's own is tried once more, for the one tile. A tile that fails then makes the
    /// source one that did not answer: nothing is kept of the others.
    @Test func aTileThatFailsTwiceFailsTheSource() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let failing = try Self.middle()
            let once = Service { url, times in try Self.isTile(url, failing) && times == 1 ? (Data(), 503) : nil }
            let record = try await once.fetcher(store).fetch(Self.box, for: "Q1", from: [Self.source()])
            #expect(try record.hasPhoto && Self.furthest(store, record) <= 8)
            #expect(once.asked.withLock { $0.count } == Self.grid().tiles.count + 1)

            let always = Service { url, _ in try Self.isTile(url, failing) ? (Data(), 503) : nil }
            await #expect(throws: AerialPhotoFetcher.Failure.answer(503)) {
                try await always.fetcher(store).fetch(Self.box, for: "Q2", from: [Self.source()])
            }
            #expect(store.record(for: "Q2") == nil)
            // Not a tile at all, or of another size.
            let words = Service { url, _ in try Self.isTile(url, failing) ? (Data("No".utf8), 200) : nil }
            let small = Service { url, _ in
                try Self.isTile(url, failing) ? (Sources.png(Sources.image(1, 1) { _, _ in [9, 9, 9] }), 200) : nil
            }
            for service in [words, small] {
                await #expect(throws: AerialPhotoLookup.Failure.unreadable) {
                    try await service.fetcher(store).fetch(Self.box, for: "Q2", from: [Self.source()])
                }
            }
        }
    }

    /// Another source's part of the place is kept meanwhile, and the tiles are asked for again a day later.
    @Test func tilesThatFailedAreAskedForAgain() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let first = Date(timeIntervalSince1970: 1_781_395_200)
            let part = Sources.Services(["part": .from(4.5425)]).fetcher(store).load
            let fetcher = AerialPhotoFetcher(store: store, pause: .zero) { url in
                url.host() == "part.example.com" ? try await part(URLRequest(url: url)) : (Data(), 500)
            }
            let record = try await fetcher.fetch(
                Self.box, for: "Q1", from: [Self.source(), Sources.source("part")], now: first)
            #expect(record.source == "part" && record.unanswered == ["tiles": first])
            #expect(record.shouldAsk(Self.source(), now: first.addingTimeInterval(86_400)))
        }
    }

    // MARK: - An ArcGIS map

    /// It answers with the picture, and with 253 for white where it has none.
    @Test func anArcGISMapsWhiteIsNoPhoto() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let source = AerialPhotoSource(
                id: "map", place: "map", publisher: "map", credit: "map", page: "https://example.com/", country: "NL",
                area: .degrees(3, 50, 8, 54), endpoint: "https://map.example.com/MapServer", service: .mapServer,
                maximumPixels: 4_000)
            func fetcher(_ border: Double) -> AerialPhotoFetcher {
                AerialPhotoFetcher(store: store, pause: .zero) { url in
                    #expect(url.path() == "/MapServer/export")
                    let image = try Sources.image(1_290, 921) { x, y in
                        let longitude = 4.54 + 0.007 * (Double(x) + 0.5) / 1_290
                        let latitude = 52.391 - 0.005 * (Double(y) + 0.5) / 921
                        return longitude < border ? [253, 253, 253] : Self.ground(longitude, latitude)
                    }
                    return (try Sources.png(image), 200)
                }
            }
            let whole = try await fetcher(0).fetch(Self.box, for: "Q1", from: [source])
            #expect(try whole.extent == Self.box && Self.furthest(store, whole) <= 1)
            #expect(try await !fetcher(180).fetch(Self.box, for: "Q2", from: [source]).hasPhoto)
            #expect(try await !fetcher(4.546).fetch(Self.box, for: "Q3", from: [source]).hasPhoto)
        }
    }
}
