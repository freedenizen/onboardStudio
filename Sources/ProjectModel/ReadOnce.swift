import Foundation

/// Slow readings, each made once and kept (#932): whoever asks for one already under way waits for that
/// one, and one nobody waits for any more can be stopped.
@MainActor public final class ReadOnce<Key: Hashable & Sendable, Value: Sendable> {
    private var kept: [Key: Value] = [:]
    private var underWay: [Key: Task<Value?, Never>] = [:]
    /// Told to stop, and perhaps not there yet: a file is parsed to its end.
    private var stopping: [Key: Task<Value?, Never>] = [:]

    public init() {}

    /// The value for `key`, made off the main thread by `read` unless it is kept or being made. `nil`
    /// when it could not be made, which is not kept, or was stopped. One that was stopped is waited for
    /// before it is begun again, so a file is never read twice at a time.
    public func value(for key: Key, read: @escaping @Sendable () async -> Value?) async -> Value? {
        if let value = kept[key] { return value }
        let task = underWay[key] ?? begin(key, read)
        let value = await task.value
        // Not one started since this was stopped.
        if underWay[key] == task { underWay[key] = nil }
        if stopping[key] == task { stopping[key] = nil }
        guard let value, !task.isCancelled else { return nil }
        if kept[key] == nil { kept[key] = value }
        return kept[key]
    }

    private func begin(_ key: Key, _ read: @escaping @Sendable () async -> Value?) -> Task<Value?, Never> {
        let last = stopping.removeValue(forKey: key)
        let task = Task.detached(priority: .userInitiated) {
            _ = await last?.value
            return Task.isCancelled ? nil : await read()
        }
        underWay[key] = task
        return task
    }

    /// Puts another value in the place of the one kept.
    public func keep(_ value: Value, for key: Key) { kept[key] = value }

    /// Stops what is being read, but for `key`: `read` finds its task cancelled.
    public func stop(except key: Key? = nil) {
        for (other, task) in underWay where other != key {
            task.cancel()
            stopping[other] = task
            underWay[other] = nil
        }
    }
}

/// Does `work` off the main thread, and has it find its task cancelled when whoever waits for it is, which a
/// detached task on its own does not.
public func offMainThread<Value: Sendable>(_ work: @escaping @Sendable () async -> Value) async -> Value {
    let task = Task.detached(priority: .userInitiated, operation: work)
    return await withTaskCancellationHandler {
        await task.value
    } onCancel: {
        task.cancel()
    }
}
