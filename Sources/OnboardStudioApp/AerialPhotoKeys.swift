import AppKit
import MediaKit
import Observation
import ProjectModel

/// The driver's own keys with the publishers that want one (#942), as the app knows them: which there are and how
/// each stands. The keys themselves are in the keychain and go from there into a request; nothing here holds one,
/// and nothing of them is in the preferences.
@MainActor @Observable final class AerialPhotoKeys {
    static let shared = AerialPhotoKeys(
        store: UITestSupport.isActive ? InMemoryAerialPhotoKeyStore() : KeychainAerialPhotoKeyStore())

    /// What is known of a source's key. A refusal is forgotten when the app quits, so each launch asks once more.
    enum Standing: Equatable {
        case unchecked, checking, works, refused, unanswered
        /// The keychain would not take it, or not let go of it.
        case notKept, notRemoved
    }

    @ObservationIgnored let store: any AerialPhotoKeyStore
    private(set) var entered: Set<String>
    private var standings: [String: Standing] = [:]
    /// How often each source's key has changed, so that what an earlier one was told is not said of the next.
    @ObservationIgnored private(set) var revisions: [String: Int] = [:]
    /// The source whose field Settings goes to, asked for by the button beside "need a free key".
    var wanted: String?

    init(store: any AerialPhotoKeyStore) {
        self.store = store
        entered = Set(AerialPhotoSource.keyed.map(\.id).filter(store.hasKey))
    }

    /// What decides who is asked for a photo.
    var known: AerialPhotoPlan.Keys {
        .init(entered: entered, refused: entered.filter { standings[$0] == .refused })
    }

    func hasKey(for source: AerialPhotoSource) -> Bool { entered.contains(source.id) }
    func standing(of source: AerialPhotoSource) -> Standing { standings[source.id] ?? .unchecked }

    /// Keeps what was typed for `source` in the place of the key there was; nothing typed changes nothing.
    /// Whether it is kept.
    @discardableResult
    func enter(_ typed: String, for source: AerialPhotoSource) -> Bool {
        guard let key = AerialPhotoKey(typed) else { return false }
        do {
            try store.save(key, for: source.id)
        } catch {
            standings[source.id] = .notKept
            return false
        }
        entered.insert(source.id)
        changed(source)
        LogbookModel.shared.fetchNewAerialPhotos()
        return true
    }

    func remove(for source: AerialPhotoSource) {
        do {
            try store.removeKey(for: source.id)
        } catch {
            standings[source.id] = .notRemoved
            return
        }
        entered.remove(source.id)
        changed(source)
    }

    private func changed(_ source: AerialPhotoSource) {
        revisions[source.id, default: 0] += 1
        standings[source.id] = nil
        AerialPhotos.shared.keyChanged(of: source)
    }

    /// Asks the publisher for one small thing with the key that is kept, and says how that went.
    func check(_ source: AerialPhotoSource) async {
        guard hasKey(for: source), standing(of: source) != .checking else { return }
        let (revision, before) = (revisions[source.id], standing(of: source))
        standings[source.id] = .checking
        let (store, answer) = (store, AerialPhotoService.answer)
        let result = await Task.detached(priority: .userInitiated) { () -> AerialPhotoKeyCheck in
            guard let key = try? store.key(for: source.id) else { return .unanswered }
            return await .of(key, for: source, load: answer)
        }.value
        guard revisions[source.id] == revision else { return }
        standings[source.id] =
            switch result {
            case .works: .works
            case .refused: .refused
            case .unanswered: .unanswered
            }
        guard before == .refused, result == .works else { return }
        AerialPhotos.shared.keyChanged(of: source)
        LogbookModel.shared.fetchNewAerialPhotos()
    }

    /// What a request for a photo told of the keys it was `asked` with, unless they have changed since: these were
    /// `refused`, and the one whose answer was `taken` was not.
    func note(refused: [String], taken: String?, asked: [String], with revisions: [String: Int]) {
        for source in asked where entered.contains(source) && self.revisions[source] == revisions[source] {
            if refused.contains(source) {
                standings[source] = .refused
            } else if source == taken {
                standings[source] = .works
            }
        }
    }

    /// Opens Settings at the field for `source`.
    func show(_ source: AerialPhotoSource, in openSettings: () -> Void) {
        wanted = source.id
        openSettings()
    }
}
