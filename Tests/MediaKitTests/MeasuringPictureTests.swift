import CoreGraphics
import Foundation
import Security
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// What a company says to an address asked for the so-many-th time; `nil` for a tile.
typealias CompanyReply = @Sendable (URL, Int) throws -> AerialPhotoFetcher.Answer?

/// #942: a company's satellite picture to measure a circuit's edges on, asked for as the app asks for one. The
/// keychain is the test's own, the companies are invented and nothing is sent.
@MainActor @Suite("A satellite picture to measure on (#942)")
struct MeasuringPictureTests {
    typealias Tiles = AerialPhotoTilesFetchTests
    nonisolated static let mapbox = AerialPhotoSource.mapbox
    nonisolated static let mapTiler = AerialPhotoSource.mapTiler
    nonisolated static let box = Tiles.box

    /// The two companies: what each says to a key, and what it was asked.
    final class Companies: Sendable {
        let asked = Mutex<[URL]>([])
        /// By host, in place of a tile.
        let replies = Mutex<[String: CompanyReply]>([:])
        /// A tile's side in pixels, by host.
        let sides = Mutex<[String: Int]>([:])

        func reply(_ source: AerialPhotoSource, _ reply: @escaping CompanyReply) {
            replies.withLock { $0[source.host] = reply }
        }

        func count(_ source: AerialPhotoSource) -> Int {
            asked.withLock { $0.count { $0.host() == source.host } }
        }

        @Sendable func answer(_ request: URLRequest) async throws -> AerialPhotoFetcher.Answer {
            let url = try #require(request.url)
            let times = asked.withLock { asked in
                asked.append(url)
                return asked.count { $0 == url }
            }
            let host = url.host() ?? ""
            if let other = try replies.withLock({ $0[host] })?(url, times) { return other }
            if url.lastPathComponent == "tiles.json" { return (Data(#"{"tiles":["https://x"]}"#.utf8), 200) }
            return (try Self.tile(url, side: sides.withLock { $0[host] } ?? 512), 200)
        }

        /// The ground where the tile is, redder to the east and greener to the north.
        static func tile(_ url: URL, side: Int) throws -> Data {
            let path = url.pathComponents.suffix(3).compactMap { Int($0.prefix { $0.isNumber }) }
            try #require(path.count == 3)
            let image = try AerialPhotoSourcesFetchTests.image(side, side) { x, y in
                let place = Tiles.place(
                    path[0], Double(path[1]) + (Double(x) + 0.5) / Double(side),
                    Double(path[2]) + (Double(y) + 0.5) / Double(side))
                return Tiles.ground(place.longitude, place.latitude)
            }
            return try AerialPhotoSourcesFetchTests.png(image)
        }
    }

    @MainActor final class Bench {
        let keychain = AerialPhotoKeyTests.Keychain()
        let companies = Companies()
        private(set) lazy var keys = AerialPhotoKeys(store: keychain.store, load: companies.answer) { _ in }

        init(_ sources: [AerialPhotoSource] = AerialPhotoSource.measuring) {
            for source in sources { keys.enter("key-\(source.place)", for: source) }
        }

        func picture(_ sources: [AerialPhotoSource] = AerialPhotoSource.measuring) async throws -> AerialPhoto {
            try await keys.measuringPicture(of: box, for: "Q1", from: sources, pause: .zero)
        }

        func answers(_ sources: [AerialPhotoSource] = AerialPhotoSource.measuring) async throws -> NoMeasuringPicture {
            do {
                _ = try await picture(sources)
            } catch let nobody as NoMeasuringPicture {
                return nobody
            }
            throw CancellationError()
        }
    }

    /// How far the picture is from the ground at its worst, of 255.
    static func furthest(_ photo: AerialPhoto) throws -> Int {
        let pixels = try #require(PicturePixels(photo.background.image))
        var furthest = 0
        for y in stride(from: 0, to: pixels.height, by: 7) {
            for x in stride(from: 0, to: pixels.width, by: 7) {
                let longitude = box.west + (box.east - box.west) * (Double(x) + 0.5) / Double(pixels.width)
                let latitude = box.north - (box.north - box.south) * (Double(y) + 0.5) / Double(pixels.height)
                let at = (y * pixels.width + x) * 4
                for (colour, level) in Tiles.ground(longitude, latitude).enumerated() {
                    furthest = max(furthest, abs(Int(pixels.bytes[at + colour]) - Int(level)))
                }
            }
        }
        return furthest
    }

    // MARK: - Who is asked

    @Test func theFirstIsAskedAndTheOtherLeftAlone() async throws {
        let bench = Bench()
        let photo = try await bench.picture()
        #expect(photo.record.source == Self.mapbox.id && photo.record.circuit == "Q1" && photo.extent == Self.box)
        #expect(photo.record.credit == "© Mapbox © OpenStreetMap © Maxar" && !photo.record.hasPhoto)
        #expect(bench.companies.count(Self.mapTiler) == 0 && bench.companies.count(Self.mapbox) < 20)
        #expect(try Self.furthest(photo) <= 6)
        #expect(bench.keys.standing(of: Self.mapbox) == .works)
        // The key goes in the address and to its own company.
        for url in bench.companies.asked.withLock({ $0 }) {
            #expect(url.query() == "access_token=key-Mapbox" && url.absoluteString.contains("@2x.jpg?"))
        }
    }

    @Test func theOtherIsAskedWhenTheFirstHasNone() async throws {
        let bench = Bench()
        bench.companies.reply(Self.mapbox) { _, _ in (Data(#"{"message":"Tile not found"}"#.utf8), 404) }
        let photo = try await bench.picture()
        #expect(photo.record.source == Self.mapTiler.id && photo.record.credit.contains("MapTiler"))
        #expect(bench.keys.standing(of: Self.mapbox) == .works, "it answered")
        for url in bench.companies.asked.withLock({ $0 }) {
            #expect(url.query() == (url.host() == Self.mapbox.host ? "access_token=key-Mapbox" : "key=key-MapTiler"))
        }
        // A 204 is MapTiler's word for a tile it has not got.
        bench.companies.reply(Self.mapTiler) { _, _ in (Data(), 204) }
        let nobody = try await bench.answers()
        #expect(nobody == .init(answers: [(Self.mapbox.id, .none), (Self.mapTiler.id, .none)]))
        #expect(
            nobody.words
                == "Mapbox has no picture of this circuit. MapTiler has no picture of this circuit.")
    }

    /// Only the companies: an open photo is asked for elsewhere, and is kept.
    @Test func nobodyElseIsAskedHere() async throws {
        let bench = Bench()
        let nobody = try await bench.answers([.usgs, .finland])
        #expect(nobody.answers.isEmpty && bench.companies.asked.withLock { $0.isEmpty })
    }

    // MARK: - What the driver is told

    @Test func eachWayOfFailingIsSaidForItself() async throws {
        let quota = Data("Monthly API request quota exceeded, account temporarily suspended".utf8)
        for (reply, answer, standing) in [
            ((Data("Invalid key".utf8), 403), NoMeasuringPicture.Answer.refused, AerialPhotoKeys.Standing.refused),
            ((quota, 403), .spent, .spent), ((Data(), 429), .spent, .spent), ((Data(), 503), .unanswered, .unchecked),
        ] {
            let bench = Bench([Self.mapTiler])
            bench.companies.reply(Self.mapTiler) { _, _ in reply }
            let nobody = try await bench.answers([Self.mapTiler])
            #expect(nobody.answers.map(\.answer) == [answer], "\(reply.1)")
            #expect(bench.keys.standing(of: Self.mapTiler) == standing)
            #expect(bench.keys.known.refused == (answer == .refused ? [Self.mapTiler.id] : []))
            // Neither is asked again and again; a silent one is once more.
            let tiles = AerialPhotoAsker.tilesAtOnce
            #expect(bench.companies.count(Self.mapTiler) <= (answer == .unanswered ? 2 * tiles : tiles))
            #expect(!nobody.words.contains("key-MapTiler") && nobody.words.contains("MapTiler"))
        }
        let words = NoMeasuringPicture(answers: [(Self.mapbox.id, .refused), (Self.mapTiler.id, .spent)]).words
        #expect(words.contains("Mapbox refused your key") && words.contains("MapTiler account has no requests left"))
    }

    @Test func aCheckTellsASpentAccountFromARefusedKey() async {
        let bench = Bench()
        for source in AerialPhotoSource.measuring {
            await bench.keys.check(source)
            #expect(bench.keys.standing(of: source) == .works, "\(source.id)")
            #expect(bench.companies.count(source) == 1, "one request, and no circuit in it")
            bench.companies.reply(source) { _, _ in (Data("quota exceeded".utf8), 403) }
            await bench.keys.check(source)
            #expect(bench.keys.standing(of: source) == .spent && !bench.keys.known.refused.contains(source.id))
            bench.companies.reply(source) { _, _ in (Data("Invalid key".utf8), 403) }
            await bench.keys.check(source)
            #expect(bench.keys.standing(of: source) == .refused)
        }
    }

    @Test func aKeychainThatGivesNoKeyIsSaidToBeAndNobodyIsAsked() async throws {
        let bench = Bench()
        bench.keychain.refusal.withLock { $0 = errSecInteractionNotAllowed }
        let nobody = try await bench.answers()
        #expect(nobody.answers.map(\.answer) == [.keyNotRead, .keyNotRead])
        #expect(bench.companies.asked.withLock { $0.isEmpty })
        #expect(bench.keys.standing(of: Self.mapbox) == .notRead)
    }

    // MARK: - What it costs

    /// Their documents do not agree on the size of a tile, so either is taken for what it is.
    @Test func tilesOfEitherSizeMakeTheSamePicture() async throws {
        for source in AerialPhotoSource.measuring {
            var sizes: [Int] = []
            for side in [512, 256] {
                let bench = Bench([source])
                bench.companies.sides.withLock { $0[source.host] = side }
                let photo = try await bench.picture([source])
                #expect(try Self.furthest(photo) <= 6, "\(source.id) of \(side)")
                sizes.append(photo.background.image.width)
            }
            #expect(sizes[0] == sizes[1], "as fine a picture of the smaller ones")
        }
        // A size nobody has said is a failure, and no picture that lies somewhere else.
        let bench = Bench([Self.mapbox])
        bench.companies.sides.withLock { $0[Self.mapbox.host] = 300 }
        #expect(try await bench.answers([Self.mapbox]).answers.map(\.answer) == [.unanswered])
    }

    /// However it goes, no more than Settings says. Every tile here is lost once, which no real service does.
    @Test func noMoreRequestsAreMadeThanTheDriverIsTold() async throws {
        let bench = Bench([Self.mapbox])
        bench.companies.sides.withLock { $0[Self.mapbox.host] = 256 }
        let tile = try Companies.tile(try #require(URL(string: "https://x/1/0/0.jpg")), side: 256)
        bench.companies.reply(Self.mapbox) { _, times in times == 1 ? (Data(), 500) : (tile, 200) }
        // The size and place that take the most tiles.
        let side = 3_530 / GeoBox.metersPerDegreeLatitude
        let large = try #require(GeoBox(west: 10, south: 0, east: 10 + side, north: side))
        await #expect(throws: NoMeasuringPicture(answers: [(Self.mapbox.id, .tooMany)])) {
            try await bench.keys.measuringPicture(of: large, for: "Q1", from: [Self.mapbox], pause: .zero)
        }
        #expect(bench.companies.count(Self.mapbox) == Self.mapbox.measuringOnly?.mostRequests)
        #expect(NoMeasuringPicture(answers: [(Self.mapbox.id, .tooMany)]).words.contains("after 1000 requests"))
    }

    /// Track Edges… was closed.
    @Test func askingStopsWithWhoeverAsked() async throws {
        let bench = Bench()
        let task = Task { try await bench.picture() }
        bench.companies.reply(Self.mapbox) { _, _ in
            task.cancel()
            return nil
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(bench.companies.count(Self.mapbox) <= 2 * AerialPhotoAsker.tilesAtOnce)
        #expect(bench.companies.count(Self.mapTiler) == 0)
    }

    /// Closed with every tile already on its way, when nothing is left to be asked for that would notice (#1000).
    /// The account was spent and the answer is true, so what it says of the key is noted all the same.
    @Test(arguments: [(nil, AerialPhotoKeys.Standing.works), (403, .refused)])
    func nobodyIsHandedAPictureTheyNoLongerWaitFor(refusal: Int?, standing: AerialPhotoKeys.Standing) async throws {
        let bench = Bench()
        let companies = bench.companies
        // On the main actor, as this test is, so it asks for nothing before the reply is there.
        let task = Task { @MainActor in try await bench.picture([Self.mapbox]) }
        companies.reply(Self.mapbox) { _, _ in
            guard companies.count(Self.mapbox) == AerialPhotoAsker.tilesAtOnce else { return nil }
            task.cancel()
            return refusal.map { (Data("Invalid key".utf8), $0) }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(companies.count(Self.mapbox) == AerialPhotoAsker.tilesAtOnce, "all of the picture, asked for at once")
        #expect(bench.keys.standing(of: Self.mapbox) == standing)
        #expect(bench.keys.known.refused == (standing == .refused ? [Self.mapbox.id] : []))
    }

    // MARK: - Where the picture is not

    /// What a request for a photo to keep may never do, whoever writes it.
    @Test nonisolated func theStoreAndItsFetcherTakeNoneOfThem() async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let companies = Companies()
            let key = try #require(AerialPhotoKey("key"))
            let fetcher = AerialPhotoFetcher(
                store: store, keys: [Self.mapbox.id: key, Self.mapTiler.id: key], pause: .zero, load: companies.answer)
            await #expect(throws: AerialPhotoLookup.Failure.unreadable) {
                try await fetcher.fetch(Self.box, for: "Q1", from: AerialPhotoSource.measuring)
            }
            #expect(companies.asked.withLock { $0.isEmpty })
            let tile = try Companies.tile(try #require(URL(string: "https://x/1/0/0.jpg")), side: 256)
            for source in AerialPhotoSource.measuring {
                let record = AerialPhotoRecord(circuit: "Q1", asked: Self.box, source: source.id)
                #expect(throws: AerialPhotoLookup.Failure.unreadable) {
                    try store.save(record, picture: tile, extent: Self.box)
                }
            }
            #expect(store.records().isEmpty && !FileManager.default.fileExists(atPath: store.directory.path))
        }
    }
}
