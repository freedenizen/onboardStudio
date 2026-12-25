import Foundation

/// Slow readings, each made once and kept (#932): whoever asks for one already under way waits for that
/// one, and one nobody waits for any more can be stopped.
@MainActor public final class ReadOnce<Key: Hashable & Sendable, Value: Sendable> {
    private var kept: [Key: Value] = [:]
    private var underWay: [Key: Task<Value?, Never>] = [:]

    public init() {}

    /// The value for `key`, made off the main thread by `read` unless it is kept or being made. `nil`
    /// when it could not be made, which is not kept, or was stopped.
    public func value(for key: Key, read: @escaping @Sendable () -> Value?) async -> Value? {
        if let value = kept[key] { return value }
        let task = underWay[key] ?? Task.detached(priority: .userInitiated, operation: read)
        underWay[key] = task
        let value = await task.value
        // Not one started since this was stopped.
        if underWay[key] == task { underWay[key] = nil }
        guard let value, !task.isCancelled else { return nil }
        if kept[key] == nil { kept[key] = value }
        return kept[key]
    }

    /// Puts another value in the place of the one kept.
    public func keep(_ value: Value, for key: Key) { kept[key] = value }

    /// Stops what is being read, but for `key`: `read` finds its task cancelled.
    public func stop(except key: Key? = nil) {
        for (other, task) in underWay where other != key {
            task.cancel()
            underWay[other] = nil
        }
    }
}
