import Foundation
import ProjectModel
import Security

/// Where the driver's own keys with publishers of aerial photos live between runs (#942), each by its source's id.
public protocol AerialPhotoKeyStore: Sendable {
    /// Whether there is one, found without reading it.
    func hasKey(for source: String) -> Bool
    func key(for source: String) throws -> AerialPhotoKey?
    /// Keeps `key` in the place of any there was.
    func save(_ key: AerialPhotoKey, for source: String) throws
    func removeKey(for source: String) throws
}

/// For tests.
public final class InMemoryAerialPhotoKeyStore: AerialPhotoKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: AerialPhotoKey] = [:]

    public init() {}

    public func hasKey(for source: String) -> Bool { lock.withLock { keys[source] != nil } }
    public func key(for source: String) -> AerialPhotoKey? { lock.withLock { keys[source] } }
    public func save(_ key: AerialPhotoKey, for source: String) { lock.withLock { keys[source] = key } }
    public func removeKey(for source: String) { lock.withLock { keys[source] = nil } }
}

/// The login keychain, as the sign-in to YouTube is kept: a password for each source, on this Mac alone.
public struct KeychainAerialPhotoKeyStore: AerialPhotoKeyStore {
    /// The keychain's four calls. A test has a keychain of its own in their place and leaves the Mac's alone.
    struct Calls: Sendable {
        var copy: @Sendable ([String: Any]) -> (OSStatus, Data?)
        var add: @Sendable ([String: Any]) -> OSStatus
        var update: @Sendable ([String: Any], [String: Any]) -> OSStatus
        var delete: @Sendable ([String: Any]) -> OSStatus

        static let system = Calls(
            copy: { query in
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                return (status, item as? Data)
            },
            add: { SecItemAdd($0 as CFDictionary, nil) },
            update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
            delete: { SecItemDelete($0 as CFDictionary) })
    }

    public struct Failure: Error, Equatable {
        public let status: OSStatus
    }

    public static let service = "com.onboardstudio.aerial-photos"
    private let calls: Calls

    public init() { self.init(calls: .system) }

    init(calls: Calls) { self.calls = calls }

    private func query(_ source: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
            kSecAttrAccount as String: source,
        ]
    }

    public func hasKey(for source: String) -> Bool {
        var query = query(source)
        // Asking for no data asks the user for nothing either.
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return calls.copy(query).0 == errSecSuccess
    }

    public func key(for source: String) throws -> AerialPhotoKey? {
        var query = query(source)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, data) = calls.copy(query)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(status: status) }
        return data.flatMap { String(data: $0, encoding: .utf8) }.flatMap(AerialPhotoKey.init)
    }

    public func save(_ key: AerialPhotoKey, for source: String) throws {
        let data = Data(key.secret.utf8)
        var status = calls.update(query(source), [kSecValueData as String: data])
        if status == errSecItemNotFound {
            var item = query(source)
            item[kSecValueData as String] = data
            // What Keychain Access lists it as.
            item[kSecAttrLabel as String] = "Onboard Studio aerial photos: \(source)"
            status = calls.add(item)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    public func removeKey(for source: String) throws {
        let status = calls.delete(query(source))
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
