import Foundation
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// Where the developer's own keys are for the tests that ask the real publishers (#951): the environment, else a file
/// outside the repository. A key goes from there into an `AerialPhotoKey`, which prints as "a key", and nowhere else.
///
/// Nobody looks for them, and nobody is asked, until a run says so: `swift test` is run many times a day, by people and
/// by programs, on Macs that have the keys.
struct RealAerialKeys: Sendable {
    /// The variable of each source, in the environment and in the file, by the source's id.
    static let names = [
        AerialPhotoSource.denmark.id: "ONBOARD_AERIAL_KEY_DENMARK",
        AerialPhotoSource.finland.id: "ONBOARD_AERIAL_KEY_FINLAND",
        AerialPhotoSource.newZealand.id: "ONBOARD_AERIAL_KEY_NEW_ZEALAND",
        AerialPhotoSource.mapbox.id: "ONBOARD_AERIAL_KEY_MAPBOX",
        AerialPhotoSource.mapTiler.id: "ONBOARD_AERIAL_KEY_MAPTILER",
    ]
    static let fileName = "ONBOARD_AERIAL_KEYS_FILE"
    /// Set to 1 by `Scripts/test-aerial-keys.sh`, for its one run. Without it no key is looked for anywhere.
    static let ask = "ONBOARD_AERIAL_ASK"
    /// Mapbox and MapTiler allow requests that a person asked for and no automated ones, so that switch does not have
    /// them asked: whoever runs the tests says so each time, on top of it.
    static let askCompanies = "ONBOARD_AERIAL_ASK_COMPANIES"

    private let keys: [String: AerialPhotoKey]
    private let mayAsk: Bool
    private let mayAskCompanies: Bool

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        read: (String) -> String? = { try? String(contentsOfFile: $0, encoding: .utf8) }
    ) {
        mayAsk = environment[Self.ask] == "1"
        guard mayAsk else {
            (keys, mayAskCompanies) = ([:], false)
            return
        }
        let path = environment[Self.fileName] ?? "~/.config/onboard-studio/aerial-photo-keys.env"
        let kept = Self.values(in: read((path as NSString).expandingTildeInPath) ?? "")
        keys = Self.names.compactMapValues { name in
            AerialPhotoKey(environment[name] ?? "") ?? AerialPhotoKey(kept[name] ?? "")
        }
        mayAskCompanies = environment[Self.askCompanies] == "1"
    }

    /// `NAME=value` on a line of its own, as a shell has it: with or without `export` and quotes.
    private static func values(in file: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in file.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].hasPrefix("#") else { continue }
            let name = parts[0].replacing("export ", with: "").trimmingCharacters(in: .whitespaces)
            values[name] = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return values
    }

    /// The key to ask `source` with; `nil` when it is not to be asked.
    subscript(source: AerialPhotoSource) -> AerialPhotoKey? {
        source.measuringOnly == nil || mayAskCompanies ? keys[source.id] : nil
    }

    /// Why `source` is not asked, for the test that is skipped.
    func reason(for source: AerialPhotoSource) -> Comment {
        guard mayAsk else { return "nobody is asked unless you say so: run Scripts/test-aerial-keys.sh" }
        guard keys[source.id] != nil else { return "no key: \(Self.names[source.id] ?? "") is empty" }
        return "not asked: its terms want a person to ask, so set \(Self.askCompanies)=1"
    }
}

/// What a publisher made of a key and a picture, in words with no key and no address in them.
struct RealAerialAnswer: Equatable, Sendable {
    enum Picture: Equatable, Sendable {
        case notAskedFor
        case read(width: Int, height: Int)
        case failed(String)
    }

    let place: String
    let check: AerialPhotoKeyCheck
    let picture: Picture
    /// How many requests it took.
    let requests: Int

    /// The line `Scripts/test-aerial-keys.sh` looks for.
    var line: String {
        let words =
            switch (check, picture) {
            case (.works, .read(let width, let height)): "works, and a picture of \(width) × \(height) pixels was read"
            case (.works, .failed(let why)): "works, but no picture was read: \(why)"
            case (.works, .notAskedFor): "works"
            case (.refused, _): "refused"
            case (.spent, _): "no requests left on the account"
            case (.unanswered, _): "no answer that says anything of the key"
            }
        return "aerial key, \(place): \(words) (\(requests) request\(requests == 1 ? "" : "s"))"
    }

    /// What is wrong with it for a publisher whose key is right, in the words a failed test prints; nothing when the key
    /// was taken and a picture was read.
    var shortcomings: [String] {
        var found: [String] = []
        switch picture {
        case .read(let width, let height) where check == .works:
            if min(width, height) <= 20 { found.append("\(line), which is too small") }
        default: found.append(line)
        }
        // One for the check, and the few tiles a square is on, each asked for twice at the most.
        if requests > 13 { found.append("\(line), which is too many") }
        return found
    }

    /// Fails the test with the shortcomings. A failed `#expect` prints its own source and the values in it beside the
    /// comment, so the one value in it is made here: never the answer, a request, an error or a key.
    func expectAPicture(sourceLocation: SourceLocation = #_sourceLocation) {
        let said = shortcomings.joined(separator: "; ")
        #expect(said.isEmpty, "\(said)", sourceLocation: sourceLocation)
    }
}

/// One publisher asked with one key, the way the app asks.
struct RealAerialQuestion: Sendable {
    let source: AerialPhotoSource
    let key: AerialPhotoKey
    var pause = Duration.seconds(2)
    /// Where a government's photo is put for as long as it takes to read it. A company's is never on disk.
    var folder = FileManager.default.temporaryDirectory
    let load: @Sendable (URLRequest) async throws -> AerialPhotoFetcher.Answer

    private final class Counter: Sendable { let count = Mutex(0) }

    /// Checks the key as Settings does and, when it works, asks for one small picture.
    func answer(around place: GeoBox) async -> RealAerialAnswer {
        let requests = Counter()
        let counted = Self(source: source, key: key, pause: pause, folder: folder) { [load] request in
            requests.count.withLock { $0 += 1 }
            return try await load(request)
        }
        let check = await AerialPhotoKeyCheck.of(key, for: source, load: counted.load)
        var picture = RealAerialAnswer.Picture.notAskedFor
        if check == .works {
            do {
                picture = try await counted.picture(of: place)
            } catch {
                picture = .failed(Self.words(for: error))
            }
        }
        return .init(place: source.place, check: check, picture: picture, requests: requests.count.withLock { $0 })
    }

    private func picture(of box: GeoBox) async throws -> RealAerialAnswer.Picture {
        let photo: AerialPhoto?
        if source.measuringOnly != nil {
            let asker = AerialPhotoAsker(keys: [source.id: key], pause: pause, load: load)
            let said = try await MeasuringPicture.ask([source], for: box, of: "test", with: asker, now: Date())
            photo = said.photo
            if photo == nil, let answer = said.answers.last?.answer { return .failed("\(answer)") }
        } else {
            let folder = folder.appending(path: "aerial-key-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let store = AerialPhotoStore(directory: folder)
            let fetcher = AerialPhotoFetcher(store: store, keys: [source.id: key], pause: pause, load: load)
            try await fetcher.fetch(box, for: "test", from: [source])
            photo = store.photo(for: "test")
        }
        guard let image = photo?.background.image else { return .failed("there was none of the place") }
        return .read(width: image.width, height: image.height)
    }

    /// An error by its kind alone. One of the system's own has the address in it, and with that a key.
    private static func words(for error: any Error) -> String {
        switch error {
        case AerialPhotoFetcher.Failure.answer(let status): "status \(status)"
        case let failure as AerialPhotoFetcher.Failure: "\(failure)"
        case is AerialPhotoFetcher.KeyRefused: "the key was refused"
        case let error as URLError: "URLError \(error.code.rawValue)"
        default: "\(type(of: error))"
        }
    }
}

/// #951: the real publishers, asked with the developer's own keys. Each test is skipped unless
/// `Scripts/test-aerial-keys.sh` runs it and there is a key; `docs/testing.md` says where the keys go.
///
/// What is asked for is a square everybody knows, a hundred metres of it, and never a circuit.
@Suite("The real publishers of aerial photos, with real keys (#951)", .serialized, .timeLimit(.minutes(5)))
struct RealAerialKeysTests {
    static let keys = RealAerialKeys()

    /// About a hundred metres round a place.
    static func square(_ latitude: Double, _ longitude: Double) -> GeoBox {
        let (up, across) = (0.00045, 0.00045 / cos(latitude * .pi / 180))
        return .degrees(longitude - across, latitude - up, longitude + across, latitude + up)
    }

    static func ask(_ source: AerialPhotoSource, around place: GeoBox) async throws {
        let key = try #require(keys[source])
        let answer = await RealAerialQuestion(source: source, key: key) { try await AerialPhotoRequest.answer(to: $0) }
            .answer(around: place)
        print(answer.line)
        answer.expectAPicture()
    }

    /// The town hall square in Copenhagen.
    @Test(.enabled(if: keys[.denmark] != nil, keys.reason(for: .denmark)))
    func denmark() async throws { try await Self.ask(.denmark, around: Self.square(55.6759, 12.5696)) }

    /// The Senate Square in Helsinki.
    @Test(.enabled(if: keys[.finland] != nil, keys.reason(for: .finland)))
    func finland() async throws { try await Self.ask(.finland, around: Self.square(60.1695, 24.9525)) }

    /// Cathedral Square in Christchurch.
    @Test(.enabled(if: keys[.newZealand] != nil, keys.reason(for: .newZealand)))
    func newZealand() async throws { try await Self.ask(.newZealand, around: Self.square(-43.5309, 172.6365)) }

    /// Trafalgar Square in London, where nobody has an open photo.
    @Test(.enabled(if: keys[.mapbox] != nil, keys.reason(for: .mapbox)))
    func mapbox() async throws { try await Self.ask(.mapbox, around: Self.square(51.508, -0.1281)) }

    @Test(.enabled(if: keys[.mapTiler] != nil, keys.reason(for: .mapTiler)))
    func mapTiler() async throws { try await Self.ask(.mapTiler, around: Self.square(51.508, -0.1281)) }
}

/// A publisher that fails, with what it answers a check and a tile, and what is said of it.
struct FailingPublisher: Sendable {
    typealias Reply = @Sendable (URLRequest) throws -> AerialPhotoFetcher.Answer
    let check: Reply
    let tile: Reply
    let says: String

    /// Every way there is: the whole address in the answer or in the error, and a key that works with no picture.
    static func ways(of source: AerialPhotoSource) throws -> [FailingPublisher] {
        let tile = try AerialPhotoSourcesFetchTests.png(
            AerialPhotoSourcesFetchTests.image(256, 256) { _, _ in [9, 9, 9] })
        let list = Data(#"{"tiles":["https://x"]}"#.utf8)
        let good: Reply = { _ in (source.key?.checkAnswer == .tileList ? list : tile, 200) }
        let echo: Reply = { ($0.url.map { Data($0.absoluteString.utf8) } ?? Data(), 401) }
        let lost: Reply = {
            throw URLError(
                .timedOut,
                userInfo: [
                    NSURLErrorFailingURLErrorKey: $0.url as Any, "headers": $0.allHTTPHeaderFields as Any,
                ])
        }
        return [
            .init(check: echo, tile: echo, says: "refused"), .init(check: lost, tile: lost, says: "no answer"),
            .init(check: good, tile: lost, says: "works, but no picture"),
            .init(check: good, tile: echo, says: "works, but no picture"),
            .init(check: good, tile: { _ in (Data(), 500) }, says: "works, but no picture"),
        ]
    }
}

/// #951: how the keys are found, and that nothing the tests above can print has one in it. The keys are made up and
/// nothing is sent.
@Suite("Where a developer's own keys are, and are not (#951)")
struct RealAerialKeysPrivacyTests {
    static let secret = "made+up/key=1"
    /// The key as it is, in an address, and as Finland has it.
    static let forms = [secret, "made%2Bup%2Fkey%3D1", "made+up", Data("\(secret):".utf8).base64EncodedString()]

    static func has(_ text: String) -> Bool { forms.contains { text.contains($0) } }

    @Test func everySourceThatWantsAKeyHasAName() {
        #expect(Set(RealAerialKeys.names.keys) == Set(AerialPhotoSource.keyed.map(\.id)))
        #expect(Set(RealAerialKeys.names.values).count == RealAerialKeys.names.count)
    }

    /// With a key for everybody in the environment and in a file: the file is not opened, and no test has a key.
    @Test(arguments: [nil, "", "0", "yes"])
    func nobodyIsAskedUntilSomebodySaysSo(said: String?) {
        var environment = Dictionary(uniqueKeysWithValues: RealAerialKeys.names.values.map { ($0, Self.secret) })
        environment[RealAerialKeys.fileName] = "/a/file/of/keys"
        environment[RealAerialKeys.askCompanies] = "1"
        environment[RealAerialKeys.ask] = said
        var opened: [String] = []
        let quiet = RealAerialKeys(environment: environment) { path in
            opened.append(path)
            return nil
        }
        #expect(opened.isEmpty)
        #expect(AerialPhotoSource.keyed.allSatisfy { quiet[$0] == nil })
        #expect(
            AerialPhotoSource.keyed.allSatisfy {
                quiet.reason(for: $0).rawValue.contains("Scripts/test-aerial-keys.sh")
            })

        environment[RealAerialKeys.ask] = "1"
        let asking = RealAerialKeys(environment: environment) { path in
            opened.append(path)
            return nil
        }
        #expect(opened == ["/a/file/of/keys"])
        #expect(AerialPhotoSource.keyed.allSatisfy { asking[$0] != nil })
    }

    @Test func theEnvironmentComesBeforeTheFile() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "keys-\(UUID().uuidString).env")
        defer { try? FileManager.default.removeItem(at: file) }
        try """
        # ONBOARD_AERIAL_KEY_NEW_ZEALAND=in-a-comment
        ONBOARD_AERIAL_KEY_DENMARK=
        ONBOARD_AERIAL_KEY_FINLAND=from=file
        export ONBOARD_AERIAL_KEY_MAPBOX="quoted"
        ONBOARD_AERIAL_KEY_MAPTILER = 'spaced'
        """.write(to: file, atomically: true, encoding: .utf8)
        var environment = [RealAerialKeys.fileName: file.path, RealAerialKeys.ask: "1"]
        let some = RealAerialKeys(environment: environment)
        #expect(some[.denmark] == nil && some[.newZealand] == nil)
        #expect(some[.finland] == AerialPhotoKey("from=file"))
        // The companies' are there and are not used until somebody says so.
        #expect(some[.mapbox] == nil && some[.mapTiler] == nil)
        #expect(some.reason(for: .mapbox).rawValue.contains("ONBOARD_AERIAL_ASK_COMPANIES=1"))
        #expect(some.reason(for: .denmark).rawValue == "no key: ONBOARD_AERIAL_KEY_DENMARK is empty")

        environment[RealAerialKeys.askCompanies] = "1"
        environment["ONBOARD_AERIAL_KEY_FINLAND"] = "from-environment"
        environment["ONBOARD_AERIAL_KEY_MAPBOX"] = ""
        let all = RealAerialKeys(environment: environment)
        #expect(all[.finland] == AerialPhotoKey("from-environment"))
        #expect(all[.mapbox] == AerialPhotoKey("quoted") && all[.mapTiler] == AerialPhotoKey("spaced"))

        let none = RealAerialKeys(environment: [
            RealAerialKeys.fileName: "/dev/null", RealAerialKeys.ask: "1", RealAerialKeys.askCompanies: "1",
        ])
        #expect(AerialPhotoSource.keyed.allSatisfy { none[$0] == nil })
    }

    static func answer(
        of source: AerialPhotoSource, failing: FailingPublisher,
        below folder: URL = FileManager.default.temporaryDirectory
    ) async throws -> RealAerialAnswer {
        let key = try #require(AerialPhotoKey(secret))
        let check = try #require(source.checkURL).path()
        let question = RealAerialQuestion(source: source, key: key, pause: .zero, folder: folder) {
            try $0.url?.path() == check ? failing.check($0) : failing.tile($0)
        }
        return await question.answer(around: RealAerialKeysTests.square(51.508, -0.1281))
    }

    /// The line, the words a failed test prints and the answer they are made of, for each way a publisher can fail.
    @Test(arguments: AerialPhotoSource.keyed.map(\.id))
    func whatAFailedTestPrintsHasNoKey(id: String) async throws {
        let source = try #require(AerialPhotoSource.named(id))
        for failing in try FailingPublisher.ways(of: source) {
            let answer = try await Self.answer(of: source, failing: failing)
            #expect(answer.line.contains(source.place) && answer.line.contains(failing.says), "\(answer.line)")
            #expect(answer.shortcomings == [answer.line])
            let words = "\(answer.shortcomings) \(answer) \(String(reflecting: answer))"
            #expect(!Self.has(words) && !words.contains("://"))
        }
    }

    @Test func aPictureTooSmallAndTooManyRequestsFallShort() {
        func shortcomings(_ width: Int, _ height: Int, requests: Int) -> Int {
            RealAerialAnswer(
                place: "Denmark", check: .works, picture: .read(width: width, height: height), requests: requests
            ).shortcomings.count
        }
        #expect(shortcomings(300, 200, requests: 13) == 0)
        #expect(shortcomings(300, 1, requests: 2) == 1)
        #expect(shortcomings(300, 200, requests: 14) == 1)
        #expect(shortcomings(1, 1, requests: 14) == 2)
    }

    /// With a publisher that answers as it should the same way of asking says so, in few requests, and leaves nothing.
    @Test(arguments: AerialPhotoSource.keyed.map(\.id))
    func aKeyThatWorksIsSaidTo(id: String) async throws {
        let source = try #require(AerialPhotoSource.named(id))
        let good = try #require(try FailingPublisher.ways(of: source).last).check
        let tile = try AerialPhotoSourcesFetchTests.png(
            AerialPhotoSourcesFetchTests.image(256, 256) { _, _ in [90, 120, 60] })
        let folder = FileManager.default.temporaryDirectory.appending(path: "keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let answer = try await Self.answer(
            of: source, failing: .init(check: good, tile: { _ in (tile, 200) }, says: "works, and a picture"),
            below: folder)
        #expect(answer.line.contains("works, and a picture"), "\(answer.line)")
        #expect(answer.shortcomings.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
