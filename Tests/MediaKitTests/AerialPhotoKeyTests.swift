import Foundation
import Security
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: the driver's own keys: where they are kept, where in a request they go, and where they never do. The keys
/// are made up, the keychain is the test's own and nothing is sent.
@Suite("Keys for aerial photos (#942)")
struct AerialPhotoKeyTests {
    static let secret = "made+up/key=1"

    static func key(_ typed: String = secret) throws -> AerialPhotoKey { try #require(AerialPhotoKey(typed)) }

    /// A publisher that takes its key at `place`.
    static func source(
        _ place: AerialPhotoSource.KeyPlace, _ id: String = "keyed", answer: AerialPhotoSource.CheckAnswer = .tile
    ) -> AerialPhotoSource {
        AerialPhotoSource(
            id: id, place: id, publisher: id, credit: "© \(id)", page: "https://example.com/", country: "NL",
            area: .degrees(3, 50, 8, 54), endpoint: "https://\(id).example.com/xyz",
            service: .tiles(AerialPhotoTilesFetchTests.tiles), maximumPixels: 4_000,
            key: .init(
                place: place, page: "https://example.com/key", holder: "your account", check: "info",
                checkAnswer: answer, refusal: "Key Invalid"))
    }

    /// The parts of the login keychain that are used, in memory, and what was asked of it.
    final class Keychain: Sendable {
        let items = Mutex<[String: Data]>([:])
        let labels = Mutex<[String]>([])
        let readWithData = Mutex(0)
        /// What it says to everything but success, as when it is locked.
        let refusal: Mutex<OSStatus>
        var answer: OSStatus { refusal.withLock { $0 } }

        init(answer: OSStatus = errSecSuccess) { refusal = Mutex(answer) }

        private static func account(_ query: [String: Any]) -> String {
            "\(query[kSecAttrService as String] ?? "")/\(query[kSecAttrAccount as String] ?? "")"
        }

        var store: KeychainAerialPhotoKeyStore {
            KeychainAerialPhotoKeyStore(
                calls: .init(
                    copy: { query in
                        guard self.answer == errSecSuccess else { return (self.answer, nil) }
                        let wantsData = query[kSecReturnData as String] as? Bool == true
                        if wantsData { self.readWithData.withLock { $0 += 1 } }
                        guard let data = self.items.withLock({ $0[Self.account(query)] }) else {
                            return (errSecItemNotFound, nil)
                        }
                        return (errSecSuccess, wantsData ? data : nil)
                    },
                    add: { item in
                        guard self.answer == errSecSuccess else { return self.answer }
                        self.labels.withLock { $0.append(item[kSecAttrLabel as String] as? String ?? "") }
                        self.items.withLock {
                            $0[Self.account(item)] = item[kSecValueData as String] as? Data
                        }
                        return errSecSuccess
                    },
                    update: { query, change in
                        guard self.answer == errSecSuccess else { return self.answer }
                        return self.items.withLock { items in
                            guard items[Self.account(query)] != nil else { return errSecItemNotFound }
                            items[Self.account(query)] = change[kSecValueData as String] as? Data
                            return errSecSuccess
                        }
                    },
                    delete: { query in
                        guard self.answer == errSecSuccess else { return self.answer }
                        return self.items.withLock {
                            $0.removeValue(forKey: Self.account(query)) == nil ? errSecItemNotFound : errSecSuccess
                        }
                    }))
        }
    }

    // MARK: - Keeping

    @Test func aKeyIsKeptReadReplacedAndRemoved() throws {
        let keychain = Keychain()
        let store = keychain.store
        #expect(!store.hasKey(for: "A"))
        #expect(try store.key(for: "A") == nil)
        try store.save(Self.key(), for: "A")
        try store.save(Self.key("another"), for: "B")
        #expect(store.hasKey(for: "A"))
        #expect(keychain.readWithData.withLock { $0 } == 1, "whether there is one is found without reading it")
        #expect(try store.key(for: "A")?.secret == Self.secret)
        try store.save(Self.key("the next"), for: "A")
        #expect(try store.key(for: "A")?.secret == "thenext")
        #expect(try store.key(for: "B")?.secret == "another")
        try store.removeKey(for: "A")
        #expect(!store.hasKey(for: "A") && store.hasKey(for: "B"))
        // There is nothing to remove, which is what was wanted.
        try store.removeKey(for: "A")
        #expect(
            keychain.items.withLock { Array($0.keys) } == ["com.onboardstudio.aerial-photos/B"])
        #expect(keychain.labels.withLock { $0 }.allSatisfy { !$0.contains("another") && !$0.contains(Self.secret) })
    }

    @Test func whatTheKeychainWillNotDoIsSaid() throws {
        let store = Keychain(answer: errSecAuthFailed).store
        #expect(!store.hasKey(for: "A"))
        let expected = KeychainAerialPhotoKeyStore.Failure(status: errSecAuthFailed)
        #expect(throws: expected) { try store.key(for: "A") }
        #expect(throws: expected) { try store.save(Self.key(), for: "A") }
        #expect(throws: expected) { try store.removeKey(for: "A") }
    }

    @Test func aKeyIsNeverPrinted() throws {
        let key = try Self.key()
        var dumped = ""
        dump([key], to: &dumped)
        let store = InMemoryAerialPhotoKeyStore()
        store.save(key, for: "A")
        for words in [
            "\(key)", String(describing: key), String(reflecting: key), String(reflecting: ["A": key]), dumped,
        ] {
            #expect(!words.contains(Self.secret) && !words.contains("made"), "\(words.count) characters of it")
        }
        #expect(String(reflecting: store.key(for: "A")).contains("a key"))
    }

    @Test func whatIsPastedAlongIsNotPartOfAKey() throws {
        #expect(try Self.key("  abc-123\n").secret == "abc-123")
        #expect(try Self.key("ab\r\nc").secret == "abc", "nothing that could begin a header of its own")
        #expect(AerialPhotoKey("") == nil && AerialPhotoKey(" \n\t") == nil)
    }

    // MARK: - Sending

    @Test func aKeyGoesWhereItsPublisherTakesIt() throws {
        let key = try Self.key()
        let header = Self.source(.header("X-Key"))
        let url = try #require(URL(string: "https://keyed.example.com/xyz/1/2/3.jpg"))
        var request = try AerialPhotoRequest.request(to: url, of: header, with: key)
        #expect(request.url == url && request.allHTTPHeaderFields == ["X-Key": Self.secret])

        request = try AerialPhotoRequest.request(to: url, of: Self.source(.userName), with: key)
        let basic = "Basic " + Data("\(Self.secret):".utf8).base64EncodedString()
        #expect(request.url == url && request.allHTTPHeaderFields == ["Authorization": basic])

        request = try AerialPhotoRequest.request(to: url, of: Self.source(.query("apikey")), with: key)
        #expect(request.url?.absoluteString == url.absoluteString + "?apikey=made%2Bup%2Fkey%3D1")
        #expect(request.allHTTPHeaderFields?.isEmpty != false)
    }

    /// Another computer, port or scheme than the source's own gets neither the key nor a request.
    @Test(arguments: [
        "https://elsewhere.example.com/xyz/1", "http://keyed.example.com/xyz/1", "https://keyed.example.com:8443/xyz",
        "https://keyed.example.com.elsewhere.org/xyz", "https://keyed.example.com@elsewhere.org/xyz", "xyz/1",
    ])
    func aKeyGoesNowhereElse(address: String) throws {
        let url = try #require(URL(string: address))
        for place in [AerialPhotoSource.KeyPlace.header("X-Key"), .userName, .query("apikey")] {
            #expect(throws: AerialPhotoFetcher.Failure.keyWithheld) {
                try AerialPhotoRequest.request(to: url, of: Self.source(place), with: Self.key())
            }
        }
    }

    @Test func aSourceThatWantsNoKeyIsSentNoneAndOneThatDoesIsNotAskedWithout() throws {
        let plain = AerialPhotoTilesFetchTests.source("plain")
        let url = try #require(URL(string: "https://plain.example.com/xyz/1/2/3.png"))
        #expect(
            try AerialPhotoRequest.request(to: url, of: plain, with: Self.key()).allHTTPHeaderFields?.isEmpty != false)
        let own = try #require(URL(string: "https://keyed.example.com/xyz/1"))
        #expect(throws: AerialPhotoFetcher.Failure.keyWithheld) {
            try AerialPhotoRequest.request(to: own, of: Self.source(.userName), with: nil)
        }
    }

    /// An answer kept from before may be to another key: with the key in a header the address is the same.
    @Test func noAnswerIsTakenFromBefore() async throws {
        let own = try #require(URL(string: "https://keyed.example.com/xyz/1"))
        for place in [AerialPhotoSource.KeyPlace.header("X-Key"), .userName, .query("apikey")] {
            let request = try AerialPhotoRequest.request(to: own, of: Self.source(place), with: Self.key())
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        }
        let plain = AerialPhotoTilesFetchTests.source("plain")
        #expect(
            try AerialPhotoRequest.request(to: own, of: plain, with: nil).cachePolicy == .reloadIgnoringLocalCacheData)
        // Nor is one kept, whatever a request says.
        #expect(AerialPhotoRequest.configuration.urlCache == nil)
        #expect(AerialPhotoRequest.configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        let policy = Mutex<URLRequest.CachePolicy?>(nil)
        _ = try await check { request in
            policy.withLock { $0 = request.cachePolicy }
            return (Data(), 200)
        }
        #expect(policy.withLock { $0 } == .reloadIgnoringLocalCacheData)
    }

    /// A service that sends a request on: only to itself, or the key would go along.
    @Test(arguments: [
        ("https://keyed.example.com/other", true), ("https://elsewhere.example.com/xyz", false),
        ("http://keyed.example.com/xyz", false), ("https://keyed.example.com:8443/xyz", false),
    ])
    func aRequestIsNotSentOnToAnotherComputer(next: String, isFollowed: Bool) async throws {
        let url = try #require(URL(string: "https://keyed.example.com/xyz?apikey=a"))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        // Never begun, so nothing is sent.
        let task = session.dataTask(with: url)
        let onward = URLRequest(url: try #require(URL(string: next)))
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil))
        let followed = await AerialPhotoRequest.SameHost().urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: onward)
        #expect((followed != nil) == isFollowed)
    }

    /// The system's own error has the whole address in it.
    @Test func whatWentWrongDoesNotSayTheAddress() throws {
        let url = try #require(URL(string: "https://keyed.example.com/xyz?apikey=\(Self.secret)"))
        let error = URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: url])
        try #require("\(error) \(error.userInfo)".contains(Self.secret))
        let said = AerialPhotoRequest.withoutAddress(error)
        #expect((said as? URLError)?.code == .timedOut)
        #expect(!"\(said) \((said as NSError).userInfo)".contains("made"))
        #expect(AerialPhotoRequest.withoutAddress(CancellationError()) is CancellationError)
        struct Other: Error { let address: URL }
        #expect(!"\(AerialPhotoRequest.withoutAddress(Other(address: url)))".contains("made"))
    }

    // MARK: - Checking

    private func check(
        _ source: AerialPhotoSource? = nil,
        _ load: @escaping @Sendable (URLRequest) async throws -> AerialPhotoFetcher.Answer
    ) async throws -> AerialPhotoKeyCheck {
        await .of(try Self.key(), for: source ?? Self.source(.header("X-Key")), load: load)
    }

    @Test func aKeyThatWorksIsToldFromOneThatIsRefusedAndFromNoAnswer() async throws {
        let picture = try AerialPhotoSourcesFetchTests.png(
            AerialPhotoSourcesFetchTests.image(4, 4) { _, _ in [9, 9, 9] })
        let asked = Mutex<[URLRequest]>([])
        let works = try await check { request in
            asked.withLock { $0.append(request) }
            return (picture, 200)
        }
        #expect(works == .works)
        let request = try #require(asked.withLock { $0 }.first)
        #expect(asked.withLock { $0.count } == 1, "one small request")
        #expect(request.url?.absoluteString == "https://keyed.example.com/xyz/info", "with no circuit in it")
        #expect(request.value(forHTTPHeaderField: "X-Key") == Self.secret)

        #expect(try await check { _ in (Data(), 401) } == .refused)
        #expect(try await check { _ in (Data(), 403) } == .refused)
        #expect(try await check { _ in (Data("{\"message\":\"Key Invalid: x\"}".utf8), 400) } == .refused)

        // None of these says anything of the key.
        #expect(try await check { _ in (Data("Bad tile".utf8), 400) } == .unanswered)
        #expect(try await check { _ in (Data(), 429) } == .unanswered)
        #expect(try await check { _ in (Data(), 503) } == .unanswered)
        #expect(try await check { _ in throw URLError(.notConnectedToInternet) } == .unanswered)
        #expect(try await check { _ in (Data("<html>Sign in to this network</html>".utf8), 200) } == .unanswered)
        // A source that wants none has none to check.
        #expect(try await check(AerialPhotoTilesFetchTests.source()) { _ in (picture, 200) } == .unanswered)
    }

    /// A 200 is no proof: it has to be what was asked for.
    @Test func anAnswerThatIsNotWhatWasAskedForProvesNothing() async throws {
        let tile = try AerialPhotoSourcesFetchTests.png(AerialPhotoSourcesFetchTests.image(4, 4) { _, _ in [9, 9, 9] })
        let list = Data(#"{"tilejson":"3.0.0","tiles":["https://keyed.example.com/{z}/{x}/{y}.webp"]}"#.utf8)
        let others = [#"{"error":"Invalid key"}"#, #"{"tiles":[]}"#, #"{"tiles":"none"}"#, "[]", "null", "<html>", ""]
            .map { Data($0.utf8) }
        let ofTiles = Self.source(.header("X-Key"))
        let ofList = Self.source(.header("X-Key"), answer: .tileList)
        #expect(try await check(ofTiles) { _ in (tile, 200) } == .works)
        #expect(try await check(ofList) { _ in (list, 200) } == .works)
        #expect(try await check(ofTiles) { _ in (list, 200) } == .unanswered)
        #expect(try await check(ofList) { _ in (tile, 200) } == .unanswered)
        for other in others {
            #expect(try await check(ofTiles) { _ in (other, 200) } == .unanswered)
            #expect(try await check(ofList) { _ in (other, 200) } == .unanswered)
        }
        #expect(AerialPhotoSource.keyed.map(\.key?.checkAnswer) == [.tile, .tile, .tileList, .tile, .tileList])
    }
}
