import Foundation
import Observation
import ProjectModel

/// The driver's own keys with the publishers that want one (#942), as the app knows them: which there are and how
/// each stands. The keys themselves are in the keychain and go from there into a request; nothing here holds one,
/// and nothing of them is in the preferences.
@MainActor @Observable public final class AerialPhotoKeys {
    /// What is said of a source's key beside its field.
    public enum Standing: Equatable, Sendable {
        case unchecked, checking, works, refused, unanswered
        /// It is a key, and its account has no requests left for now.
        case spent
        /// There is one, and the keychain did not give it, so nobody was asked anything.
        case notRead
        /// The keychain would not take it, or not let go of it.
        case notKept, notRemoved
    }

    /// Why a source is not asked by itself for now, though there is a key for it. It holds until the key is another
    /// or is found to work, whatever is said beside the field meanwhile. The app forgets it when it quits, so each
    /// launch asks once more.
    private enum Block { case refused, notRead }

    /// Nobody could be asked for a photo: the keychain gave none of the keys, or they are gone from it.
    public struct NoneRead: Error, Equatable {}

    @ObservationIgnored let store: any AerialPhotoKeyStore
    @ObservationIgnored private let load: @Sendable (URLRequest) async throws -> AerialPhotoFetcher.Answer
    /// A source that could not be asked can be now, for the circuits that were waiting for it.
    @ObservationIgnored private let canAskAgain: (AerialPhotoSource) -> Void
    public private(set) var entered: Set<String>
    private var standings: [String: Standing] = [:]
    private var blocks: [String: Block] = [:]
    /// How often each source's key has changed, so that what an earlier one was told is not said of the next.
    @ObservationIgnored private var revisions: [String: Int] = [:]
    /// The source whose field Settings goes to, asked for by the button beside "need a free key".
    public var wanted: String?

    /// `load` is the request itself, the app's or a test's.
    public init(
        store: any AerialPhotoKeyStore,
        load: @escaping @Sendable (URLRequest) async throws -> AerialPhotoFetcher.Answer,
        canAskAgain: @escaping (AerialPhotoSource) -> Void
    ) {
        self.store = store
        self.load = load
        self.canAskAgain = canAskAgain
        entered = Set(AerialPhotoSource.keyed.map(\.id).filter(store.hasKey))
    }

    /// What decides who is asked for a photo.
    public var known: AerialPhotoPlan.Keys {
        .init(
            entered: entered, refused: Set(blocks.filter { $0.value == .refused }.keys),
            notRead: Set(blocks.filter { $0.value == .notRead }.keys))
    }

    public func hasKey(for source: AerialPhotoSource) -> Bool { entered.contains(source.id) }
    public func standing(of source: AerialPhotoSource) -> Standing { standings[source.id] ?? .unchecked }

    // MARK: - Entering and removing

    /// Keeps what was typed for `source` in the place of the key there was; nothing typed changes nothing.
    /// Whether it is kept.
    @discardableResult
    public func enter(_ typed: String, for source: AerialPhotoSource) -> Bool {
        guard let key = AerialPhotoKey(typed) else { return false }
        do {
            try store.save(key, for: source.id)
        } catch {
            standings[source.id] = .notKept
            return false
        }
        forget(source.id)
        entered.insert(source.id)
        canAskAgain(source)
        return true
    }

    public func remove(for source: AerialPhotoSource) {
        do {
            try store.removeKey(for: source.id)
        } catch {
            standings[source.id] = .notRemoved
            return
        }
        forget(source.id)
    }

    /// There is no key for `source` any more, or another.
    private func forget(_ source: String) {
        entered.remove(source)
        revisions[source, default: 0] += 1
        (standings[source], blocks[source]) = (nil, nil)
    }

    // MARK: - Reading

    /// What the keychain says of each source's key, read away from the main thread, and noted: one that is gone is
    /// no longer entered. The keys are for the request about to be made.
    private func read(_ sources: [String]) async -> [String: AerialPhotoKey] {
        let (store, before) = (store, revisions)
        let answers = await Task.detached(priority: .userInitiated) {
            sources.map { source in (source, Result { try store.key(for: source) }) }
        }.value
        var keys: [String: AerialPhotoKey] = [:]
        for (source, answer) in answers where revisions[source] == before[source] {
            switch answer {
            case .success(let key?):
                keys[source] = key
                if blocks[source] == .notRead { blocks[source] = nil }
            case .success(nil): forget(source)
            case .failure: (standings[source], blocks[source]) = (.notRead, .notRead)
            }
        }
        return keys
    }

    // MARK: - Checking

    /// Asks the publisher for one small thing with the key that is kept, and says how that went.
    public func check(_ source: AerialPhotoSource) async {
        let id = source.id
        guard hasKey(for: source), standing(of: source) != .checking else { return }
        let (revision, wasBlocked) = (revisions[id], blocks[id] != nil)
        standings[id] = .checking
        guard let key = await read([id])[id] else { return }
        let load = load
        let result = await Task.detached(priority: .userInitiated) {
            await AerialPhotoKeyCheck.of(key, for: source, load: load)
        }.value
        guard revisions[id] == revision else { return }
        switch result {
        case .works: (standings[id], blocks[id]) = (.works, nil)
        case .refused: (standings[id], blocks[id]) = (.refused, .refused)
        case .spent: (standings[id], blocks[id]) = (.spent, nil)
        case .unanswered: standings[id] = .unanswered
        }
        if wasBlocked, blocks[id] == nil { canAskAgain(source) }
    }

    // MARK: - Asking for a photo

    /// `AerialPhotoFetcher.fetch` with the keys the `sources` want, and what it tells of them noted. `others` would
    /// be asked if they had a key that works, which a photo of a part of the place is kept with. Throws `NoneRead`
    /// when there was nobody to ask without a key the keychain did not give.
    public func fetch(
        _ box: GeoBox, for circuit: String, from sources: [AerialPhotoSource], others: [AerialPhotoSource] = [],
        into photos: AerialPhotoStore, sessionsThrough: Date? = nil, now: Date = Date()
    ) async throws -> AerialPhotoRecord {
        let blocked = Set(blocks.keys)
        let keys = await read(sources.filter { $0.key != nil }.map(\.id))
        guard sources.contains(where: { $0.key == nil || keys[$0.id] != nil }) else { throw NoneRead() }
        let before = revisions
        /// Those with their key as it was when they were asked.
        var asked: [String] { keys.keys.filter { revisions[$0] == before[$0] } }
        do {
            let load = load
            let kept = try await Task.detached(priority: .utility) {
                try await AerialPhotoFetcher(store: photos, keys: keys, load: load)
                    .fetch(box, for: circuit, from: sources + others, sessionsThrough: sessionsThrough, now: now)
            }.value
            for id in asked {
                if kept.wantingKey?.contains(id) == true {
                    (standings[id], blocks[id]) = (.refused, .refused)
                } else if kept.hasAnswer(of: id, at: now) {
                    (standings[id], blocks[id]) = (.works, nil)
                }
            }
            askAgain(blocked)
            return kept
        } catch let refusal as AerialPhotoFetcher.KeyRefused {
            for id in asked where refusal.sources.contains(id) {
                (standings[id], blocks[id]) = (.refused, .refused)
            }
            askAgain(blocked)
            throw refusal
        } catch {
            askAgain(blocked)
            throw error
        }
    }

    // MARK: - Asking for a picture to measure on

    /// A company's satellite picture of `box`, to measure a circuit's edges on (#942): the first of the `sources`, in
    /// order, that has one, with the key it wants. It is in memory alone and goes when whoever asked lets go of it.
    /// Throws `NoMeasuringPicture`, which says what each of them answered, or `CancellationError` to a caller that
    /// was cancelled, however far the asking had come.
    public func measuringPicture(
        of box: GeoBox, for circuit: String, from sources: [AerialPhotoSource], pause: Duration = .seconds(2),
        now: Date = Date()
    ) async throws -> AerialPhoto {
        let wanted = sources.filter { $0.measuringOnly != nil }
        let keys = await read(wanted.map(\.id))
        let (before, load) = (revisions, load)
        let asking = Task.detached(priority: .userInitiated) {
            try await MeasuringPicture.ask(
                wanted, for: box, of: circuit, with: AerialPhotoAsker(keys: keys, pause: pause, load: load), now: now)
        }
        // Whoever closes the sheet spends no more of the account.
        let said = try await withTaskCancellationHandler {
            try await asking.value
        } onCancel: {
            asking.cancel()
        }
        for (id, answer) in said.answers where keys[id] != nil && revisions[id] == before[id] {
            switch answer {
            case .picture, .none: (standings[id], blocks[id]) = (.works, nil)
            case .refused: (standings[id], blocks[id]) = (.refused, .refused)
            case .spent: (standings[id], blocks[id]) = (.spent, nil)
            case .unanswered, .tooMany, .keyNotRead: break
            }
        }
        // The asking looks for a cancel before each request, so not once the last ones are on their way (#1000). What
        // they said of the keys is true whoever waits for it, and is noted above; the picture is for nobody.
        try Task.checkCancellation()
        guard let photo = said.photo else { throw NoMeasuringPicture(answers: said.answers) }
        return photo
    }

    /// Those of the `blocked` that have been found not to be.
    private func askAgain(_ blocked: Set<String>) {
        for source in AerialPhotoSource.keyed
        where blocked.contains(source.id) && blocks[source.id] == nil && hasKey(for: source) {
            canAskAgain(source)
        }
    }
}
