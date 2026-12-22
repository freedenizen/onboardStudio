import CoreGraphics
import Foundation
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: photos from publishers that want a key. The services are invented and nothing is sent.
@Suite("Aerial photos with a key (#942)")
struct AerialPhotoKeyedFetchTests {
    typealias Keys = AerialPhotoKeyTests
    typealias Tiles = AerialPhotoTilesFetchTests

    static let keyed = Keys.source(.header("X-Key"))
    static let other = Keys.source(.query("apikey"), "other")
    static let plain = Tiles.source("plain")

    /// The services by their host's first word, those with a key taking only `good`.
    final class Services: Sendable {
        let asked = Mutex<[URLRequest]>([])
        let answers: [String: Int]
        let good: String

        /// `answers`: what a service says in place of a tile.
        init(good: String = "good", _ answers: [String: Int] = [:]) {
            self.good = good
            self.answers = answers
        }

        var hosts: [String] {
            asked.withLock { $0 }.compactMap { $0.url?.host()?.split(separator: ".").first.map(String.init) }
        }

        func fetcher(_ store: AerialPhotoStore, _ keys: [String: String]) throws -> AerialPhotoFetcher {
            AerialPhotoFetcher(store: store, keys: try keys.mapValues { try Keys.key($0) }, pause: .zero) { request in
                self.asked.withLock { $0.append(request) }
                let url = try #require(request.url)
                let name = try #require(url.host()?.split(separator: ".").first.map(String.init))
                if name != "plain" {
                    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    let key = request.value(forHTTPHeaderField: "X-Key") ?? query?.first?.value
                    guard key == self.good else { return (Data(), 401) }
                }
                if let status = self.answers[name] { return (Data(), status) }
                let at = try Tiles.numbers(url)
                let tile = try Tiles.tile(at[0], at[1], at[2], Tiles.ground)
                return (try AerialPhotoSourcesFetchTests.png(tile), 200)
            }
        }
    }

    private func inStore(_ body: (AerialPhotoStore) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "keyed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(AerialPhotoStore(directory: folder))
    }

    @Test func aPhotoComesWithTheKeyInEveryRequest() async throws {
        try await inStore { store in
            let services = Services()
            let record = try await services.fetcher(store, ["keyed": "good"]).fetch(
                Tiles.box, for: "Q1", from: [Self.keyed])
            #expect(record.hasPhoto && record.source == "keyed" && record.wantingKey == nil)
            #expect(try Tiles.furthest(store, record) <= 6)
            let asked = services.asked.withLock { $0 }
            #expect(asked.count > 1 && asked.allSatisfy { $0.value(forHTTPHeaderField: "X-Key") == "good" })
            // Nothing of the key is with the photo.
            let kept = try JSONEncoder().encode(record)
            #expect(kept.range(of: Data("good".utf8)) == nil)
        }
    }

    /// Each publisher gets its own key, and one that wants none gets none.
    @Test func noPublisherGetsAnothersKey() async throws {
        try await inStore { store in
            let asked = Mutex<[URLRequest]>([])
            let keys = ["keyed": try Keys.key("the-first"), "other": try Keys.key("the-second")]
            let fetcher = AerialPhotoFetcher(store: store, keys: keys, pause: .zero) { request in
                asked.withLock { $0.append(request) }
                return (Data(), 404)
            }
            _ = try await fetcher.fetch(Tiles.box, for: "Q1", from: [Self.plain, Self.keyed, Self.other])
            var hosts: Set<String> = []
            for request in asked.withLock({ $0 }) {
                let url = try #require(request.url)
                let host = try #require(url.host())
                hosts.insert(host)
                let header = request.value(forHTTPHeaderField: "X-Key")
                #expect(header == (host == "keyed.example.com" ? "the-first" : nil))
                #expect(url.query() == (host == "other.example.com" ? "apikey=the-second" : nil))
                #expect(request.allHTTPHeaderFields?.count ?? 0 == (header == nil ? 0 : 1))
            }
            #expect(hosts == ["plain.example.com", "keyed.example.com", "other.example.com"])
        }
    }

    @Test func withNoKeyNobodyIsAsked() async throws {
        try await inStore { store in
            let services = Services()
            let fetcher = try services.fetcher(store, ["other": "good"])
            await #expect(throws: AerialPhotoLookup.Failure.unreadable) {
                try await fetcher.fetch(Tiles.box, for: "Q1", from: [Self.keyed])
            }
            #expect(services.hosts.isEmpty && store.record(for: "Q1") == nil)
        }
    }

    /// A refusal is asked for once and is neither "none there" nor "did not answer". That another had none is kept.
    @Test func aRefusedKeyIsSaidToBeRefused() async throws {
        try await inStore { store in
            let services = Services(["plain": 404])
            let refusal = AerialPhotoFetcher.KeyRefused(sources: ["keyed"])
            let fetcher = try services.fetcher(store, ["keyed": "bad"])
            await #expect(throws: refusal) { try await fetcher.fetch(Tiles.box, for: "Q1", from: [Self.keyed]) }
            #expect(store.record(for: "Q1") == nil)
            // Those under way when the first is refused may have been sent; a second try is not.
            #expect(services.hosts.count <= AerialPhotoFetcher.tilesAtOnce)

            await #expect(throws: refusal) {
                try await fetcher.fetch(Tiles.box, for: "Q1", from: [Self.plain, Self.keyed])
            }
            let record = try #require(store.record(for: "Q1"))
            #expect(record.hadNone(Self.plain) && !record.hadNone(Self.keyed) && !record.didNotAnswer(Self.keyed))
            #expect(!record.shouldAsk(Self.plain) && record.shouldAsk(Self.keyed), "asked as soon as the key changes")

            let kept = try await services.fetcher(store, ["keyed": "good"]).fetch(
                Tiles.box, for: "Q1", from: [Self.keyed])
            #expect(kept.source == "keyed" && kept.hasPhoto)
        }
    }

    /// LINZ says it with a 400 and words.
    @Test func aRefusalInWordsIsOne() async throws {
        try await inStore { store in
            let words = Data(#"{"status":400,"message":"Key Invalid: malformed"}"#.utf8)
            let fetcher = AerialPhotoFetcher(store: store, keys: ["keyed": try Keys.key()], pause: .zero) { _ in
                (words, 400)
            }
            await #expect(throws: AerialPhotoFetcher.KeyRefused(sources: ["keyed"])) {
                try await fetcher.fetch(Tiles.box, for: "Q1", from: [Self.keyed])
            }
        }
    }

    /// Too many requests, or a server that is down, says nothing of the key.
    @Test(arguments: [429, 500, 503]) func aServerThatCannotIsNoRefusal(status: Int) async throws {
        try await inStore { store in
            let fetcher = try Services(["keyed": status]).fetcher(store, ["keyed": "good"])
            await #expect(throws: AerialPhotoFetcher.Failure.answer(status)) {
                try await fetcher.fetch(Tiles.box, for: "Q1", from: [Self.keyed])
            }
        }
    }

    /// As at a border: with a photo of a part of the place, the one that may have the whole is asked for it as soon
    /// as there is a key that works, and not before.
    @Test func aPhotoOfAPartIsMadeWholeOnceThereIsAKey() async throws {
        try await inStore { store in
            let middle = (Tiles.box.west + Tiles.box.east) / 2
            let half = Tiles.Service { url, _ in
                let at = try Tiles.numbers(url)
                let tile = try Tiles.tile(at[0], at[1], at[2]) { longitude, latitude in
                    longitude < middle ? [255, 255, 255] : Tiles.ground(longitude, latitude)
                }
                return (try AerialPhotoSourcesFetchTests.png(tile), 200)
            }
            let part = try await half.fetcher(store).fetch(Tiles.box, for: "Q1", from: [Self.plain, Self.keyed])
            #expect(part.source == "plain" && part.wantingKey == ["keyed"] && part.unanswered == nil)
            #expect(part.shouldAsk(Self.keyed) && !part.shouldAsk(Self.plain))
            let reread = try #require(store.record(for: "Q1"))
            #expect(reread == part)

            // Refused: the photo there is stays, and the wish with it.
            let services = Services()
            let still = try await services.fetcher(store, ["keyed": "bad"]).fetch(
                Tiles.box, for: "Q1", from: [Self.keyed])
            #expect(still.picture == part.picture && still.wantingKey == ["keyed"])
            let whole = try await services.fetcher(store, ["keyed": "good"]).fetch(
                Tiles.box, for: "Q1", from: [Self.keyed])
            #expect(whole.source == "keyed" && whole.wantingKey == nil && !whole.shouldAsk(Self.keyed))
        }
    }
}
