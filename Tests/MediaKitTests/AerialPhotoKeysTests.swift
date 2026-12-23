import Foundation
import Security
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: the model behind Settings and the circuit's card, as the app runs it: keys entered, checked, refused, not
/// read and removed. The keychain is the test's own, the publishers are invented and nothing is sent.
@MainActor @Suite("The driver's keys as the app knows them (#942)")
struct AerialPhotoKeysTests {
    static let finland = AerialPhotoSource.finland
    static let denmark = AerialPhotoSource.denmark
    /// Round a public circuit's place in Finland, small enough for a few tiles.
    static let box = GeoBox.degrees(26.48, 60.878, 26.487, 60.882)

    /// How the publishers answer: a key in `good` works, any other is refused.
    final class Publishers: Sendable {
        let good = Mutex<Set<String>>([])
        let isSilent = Mutex(false)
        let hasPhotos = Mutex(true)
        let asked = Mutex(0)
        /// Any will do: these tests are of the keys.
        let tile = Result {
            try AerialPhotoSourcesFetchTests.png(
                AerialPhotoSourcesFetchTests.image(256, 256) { x, y in [90, UInt8(x / 2), UInt8(y / 2)] })
        }

        @Sendable func answer(_ request: URLRequest) async throws -> AerialPhotoFetcher.Answer {
            asked.withLock { $0 += 1 }
            if isSilent.withLock({ $0 }) { throw URLError(.timedOut) }
            let url = try #require(request.url)
            let basic = request.value(forHTTPHeaderField: "Authorization")?.dropFirst(6)
            let key =
                basic.flatMap { Data(base64Encoded: String($0)) }.flatMap { String(data: $0, encoding: .utf8) }?
                .dropLast().description
                ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
            guard let key, good.withLock({ $0.contains(key) }) else { return (Data(), 401) }
            guard hasPhotos.withLock({ $0 }) || url.path().hasSuffix("5/9/18.jpg") else { return (Data(), 404) }
            return (try tile.get(), 200)
        }
    }

    /// The model with what it is given, and which sources it said can be asked again.
    @MainActor final class Bench {
        let keychain = AerialPhotoKeyTests.Keychain()
        let publishers = Publishers()
        private(set) var again: [String] = []
        private(set) lazy var keys = AerialPhotoKeys(store: keychain.store, load: publishers.answer) { [unowned self] in
            again.append($0.id)
        }

        /// What was said since the last time.
        func saidAgain() -> [String] {
            defer { again = [] }
            return again
        }

        func fetch(
            _ source: AerialPhotoSource = finland, others: [AerialPhotoSource] = [], into store: AerialPhotoStore
        ) async throws -> AerialPhotoRecord {
            try await keys.fetch(box, for: source == finland ? "Q1" : "Q2", from: [source], others: others, into: store)
        }
    }

    private func inStore(_ body: (AerialPhotoStore, URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "keys-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(AerialPhotoStore(directory: folder), folder)
    }

    @Test func aKeyIsCheckedAndAnotherIsJudgedForItself() async {
        let bench = Bench()
        bench.publishers.good.withLock { $0 = ["good"] }
        let keys = bench.keys
        #expect(!keys.hasKey(for: Self.finland) && !keys.enter("  ", for: Self.finland))
        await keys.check(Self.finland)
        #expect(bench.publishers.asked.withLock { $0 } == 0, "there is no key to check")

        #expect(keys.enter("good", for: Self.finland) && keys.standing(of: Self.finland) == .unchecked)
        await keys.check(Self.finland)
        #expect(keys.standing(of: Self.finland) == .works && keys.known == .init(entered: [Self.finland.id]))
        // Another typed over it is not vouched for by the last, and is asked about.
        keys.enter("wrong", for: Self.finland)
        #expect(keys.standing(of: Self.finland) == .unchecked)
        await keys.check(Self.finland)
        #expect(keys.standing(of: Self.finland) == .refused && keys.known.refused == [Self.finland.id])
        #expect(bench.publishers.asked.withLock { $0 } == 2)
        keys.remove(for: Self.finland)
        #expect(keys.known == .none && keys.standing(of: Self.finland) == .unchecked)
        #expect(bench.keychain.items.withLock { $0.isEmpty })
    }

    /// A new key can take minutes to work, and a check in between may get no answer: the refusal still holds, and the
    /// circuits it stopped are asked about when the key works.
    @Test func aRefusedKeyThatWorksLaterStartsTheAskingWhateverCameBetween() async {
        let bench = Bench()
        let keys = bench.keys
        keys.enter("new", for: Self.finland)
        #expect(bench.saidAgain() == [Self.finland.id])
        await keys.check(Self.finland)
        #expect(keys.standing(of: Self.finland) == .refused)
        bench.publishers.isSilent.withLock { $0 = true }
        await keys.check(Self.finland)
        #expect(keys.standing(of: Self.finland) == .unanswered && keys.known.refused == [Self.finland.id])
        #expect(bench.saidAgain().isEmpty)

        bench.publishers.isSilent.withLock { $0 = false }
        bench.publishers.good.withLock { $0 = ["new"] }
        await keys.check(Self.finland)
        #expect(keys.standing(of: Self.finland) == .works && keys.known.refused.isEmpty)
        #expect(bench.saidAgain() == [Self.finland.id])
        await keys.check(Self.finland)
        #expect(bench.saidAgain().isEmpty, "nothing was waiting")
    }

    @Test func aPhotoTellsOfTheKeyToo() async throws {
        try await inStore { store, _ in
            let bench = Bench()
            let keys = bench.keys
            keys.enter("new", for: Self.finland)
            await #expect(throws: AerialPhotoFetcher.KeyRefused(sources: [Self.finland.id])) {
                try await bench.fetch(into: store)
            }
            #expect(keys.standing(of: Self.finland) == .refused && keys.known.refused == [Self.finland.id])
            _ = bench.saidAgain()
            // Get Aerial Photo asks all the same. That there is none of this place, said to a key, is said to one that
            // works, and other circuits may be waiting.
            bench.publishers.good.withLock { $0 = ["new"] }
            bench.publishers.hasPhotos.withLock { $0 = false }
            let none = try await bench.fetch(into: store)
            #expect(!none.hasPhoto)
            #expect(keys.standing(of: Self.finland) == .works && keys.known.refused.isEmpty)
            #expect(bench.saidAgain() == [Self.finland.id])
            bench.publishers.hasPhotos.withLock { $0 = true }
            let photo = try await bench.fetch(into: store)
            #expect(photo.source == Self.finland.id)
        }
    }

    // MARK: - A keychain that does not give the key

    @Test func aKeychainThatWillNotGiveTheKeyIsSaidToBe() async throws {
        try await inStore { store, _ in
            let bench = Bench()
            bench.publishers.good.withLock { $0 = ["good"] }
            let keys = bench.keys
            keys.enter("good", for: Self.finland)
            _ = bench.saidAgain()
            bench.keychain.refusal.withLock { $0 = errSecInteractionNotAllowed }
            await keys.check(Self.finland)
            #expect(keys.standing(of: Self.finland) == .notRead && keys.hasKey(for: Self.finland))
            await #expect(throws: AerialPhotoKeys.NoneRead()) { try await bench.fetch(into: store) }
            #expect(keys.known == .init(entered: [Self.finland.id], notRead: [Self.finland.id]))
            #expect(bench.publishers.asked.withLock { $0 } == 0, "nobody was asked")
            #expect(store.record(for: "Q1") == nil && bench.saidAgain().isEmpty)

            // Unlocked, by hand: the photo comes, and others waiting are asked about.
            bench.keychain.refusal.withLock { $0 = errSecSuccess }
            let photo = try await bench.fetch(into: store)
            #expect(photo.hasPhoto)
            #expect(keys.standing(of: Self.finland) == .works && keys.known.notRead.isEmpty)
            #expect(bench.saidAgain() == [Self.finland.id])
        }
    }

    /// Deleted in Keychain Access while the app runs: there is no key any more, and it is said so.
    @Test func aKeyThatIsGoneIsNoLongerEntered() async throws {
        try await inStore { store, _ in
            let circuit = try #require(CircuitCatalog.all.first { $0.country == "FI" })
            for isCheck in [true, false] {
                let bench = Bench()
                let keys = bench.keys
                keys.enter("good", for: Self.finland)
                bench.keychain.items.withLock { $0 = [:] }
                #expect(keys.hasKey(for: Self.finland))
                if isCheck {
                    await keys.check(Self.finland)
                } else {
                    await #expect(throws: AerialPhotoKeys.NoneRead()) { try await bench.fetch(into: store) }
                }
                #expect(!keys.hasKey(for: Self.finland) && keys.known == .none)
                #expect(keys.standing(of: Self.finland) == .unchecked)
                #expect(bench.publishers.asked.withLock { $0 } == 0)
                #expect(
                    AerialPhotoPlan.line(for: circuit, record: nil, keys: keys.known)
                        == "Aerial photos of Finland need a free key of your own")
            }
        }
    }

    @Test func aKeyThatCannotBeKeptOrRemovedLeavesWhatThereWas() async {
        let bench = Bench()
        bench.keys.enter("good", for: Self.finland)
        bench.keychain.refusal.withLock { $0 = errSecAuthFailed }
        #expect(!bench.keys.enter("another", for: Self.finland))
        #expect(bench.keys.standing(of: Self.finland) == .notKept && bench.keys.hasKey(for: Self.finland))
        bench.keys.remove(for: Self.finland)
        #expect(bench.keys.standing(of: Self.finland) == .notRemoved && bench.keys.hasKey(for: Self.finland))
    }

    // MARK: - Where a key is not

    /// The whole life of two keys, one of them in the address of every request, and then a look for them in the
    /// preferences and in all that was written beside the photos.
    @Test func nothingOfAKeyIsLeftInThePreferencesOrWithThePhotos() async throws {
        try await inStore { store, folder in
            let (good, bad) = ("good\(UUID().uuidString)", "bad\(UUID().uuidString)")
            let bench = Bench()
            bench.publishers.good.withLock { $0 = [good] }
            let keys = bench.keys
            for source in [Self.denmark, Self.finland] {
                keys.enter(bad, for: source)
                await keys.check(source)
                await #expect(throws: AerialPhotoFetcher.KeyRefused.self) { try await bench.fetch(source, into: store) }
                keys.enter(good, for: source)
                await keys.check(source)
                #expect(keys.standing(of: source) == .works)
                let photo = try await bench.fetch(source, into: store)
                #expect(photo.source == source.id)
            }
            keys.remove(for: Self.denmark)

            let secrets = [good, bad].flatMap {
                [$0, Data($0.utf8).base64EncodedString(), Data("\($0):".utf8).base64EncodedString()]
            }
            let preferences = "\(UserDefaults.standard.dictionaryRepresentation())"
            #expect(secrets.allSatisfy { !preferences.contains($0) })
            let files = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
            #expect(files.count >= 2, "a record and a picture were looked at")
            for file in files {
                let data = (try? Data(contentsOf: folder.appending(path: file))) ?? Data()
                #expect(secrets.allSatisfy { !file.contains($0) && data.range(of: Data($0.utf8)) == nil }, "\(file)")
            }
        }
    }
}
