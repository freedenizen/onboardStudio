import Foundation
import ProjectModel

/// The driver's own key with a publisher of aerial photos (#942). It says what it is and never what it says: not
/// when it is printed, put in a message or looked at in a debugger.
public struct AerialPhotoKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let secret: String

    /// What was typed or pasted, without the spaces and line ends that come along; `nil` when that leaves nothing.
    public init?(_ typed: String) {
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: typed.unicodeScalars.filter { !Self.stray.contains($0) })
        secret = String(kept)
        if secret.isEmpty { return nil }
    }

    private static let stray = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)

    public var description: String { "a key" }
    public var debugDescription: String { description }
}

extension AerialPhotoKey: CustomReflectable {
    public var customMirror: Swift.Mirror { Swift.Mirror(self, children: [(label: String?, value: Any)]()) }
}

/// How a check of a key went.
public enum AerialPhotoKeyCheck: Equatable, Sendable {
    case works, refused
    /// The key's account has no requests left for now, which says that the key is one.
    case spent
    /// The publisher could not be reached or said something else, which says nothing of the key.
    case unanswered

    /// Asks `source` for one small thing with `key`, which has no circuit in it. `load` is the request itself, the
    /// app's or a test's.
    public static func of(
        _ key: AerialPhotoKey, for source: AerialPhotoSource,
        load: @Sendable (URLRequest) async throws -> AerialPhotoFetcher.Answer
    ) async -> AerialPhotoKeyCheck {
        guard let url = source.checkURL, let need = source.key,
            let request = try? AerialPhotoRequest.request(to: url, of: source, with: key),
            let (data, status) = try? await load(request)
        else { return .unanswered }
        if need.isSpent(status: status, data) { return .spent }
        if need.isRefusal(status: status, data) { return .refused }
        // Anything but what was asked for says nothing: a message, or the page of a network to sign in to.
        let isAnswer =
            switch need.checkAnswer {
            case .tile: AerialPhotoStore.image(from: data) != nil
            case .tileList: isTileList(data)
            }
        return status == 200 && isAnswer ? .works : .unanswered
    }

    /// Whether `data` is a TileJSON document, which names where its tiles are.
    private static func isTileList(_ data: Data) -> Bool {
        let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (document?["tiles"] as? [String])?.isEmpty == false
    }
}

extension AerialPhotoRequest {
    /// The request for `url` with the key `source` wants in the place it wants it. A key goes to its own source's
    /// computer: with any other address there is no request.
    static func request(to url: URL, of source: AerialPhotoSource, with key: AerialPhotoKey?) throws -> URLRequest {
        // Each is a question to the publisher: an answer kept from before may be to another key.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        guard let need = source.key else { return request }
        guard let key, source.isOwn(url) else { throw AerialPhotoFetcher.Failure.keyWithheld }
        switch need.place {
        case .header(let name): request.setValue(key.secret, forHTTPHeaderField: name)
        case .userName:
            let credentials = Data("\(key.secret):".utf8).base64EncodedString()
            request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        case .query(let name):
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                let value = key.secret.addingPercentEncoding(withAllowedCharacters: Self.plain)
            else { throw AerialPhotoFetcher.Failure.keyWithheld }
            components.percentEncodedQueryItems =
                (components.percentEncodedQueryItems ?? []) + [URLQueryItem(name: name, value: value)]
            request.url = components.url
        }
        return request
    }

    /// What a parameter has as it is. A plus sign is not among them: a server may read it as a space.
    private static let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
}
