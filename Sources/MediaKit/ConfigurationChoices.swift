import Foundation
import Observation
import ProjectModel

/// The configurations chosen for sessions whose laps have to be read again for it (#983, #934): one change of a
/// session at a time, as each takes a reading of its file, and the last one chosen is the one it ends with.
@MainActor @Observable
public final class ConfigurationChoices {
    private struct Choice: Equatable {
        var configuration: String?
    }

    /// What each session is being filed under, or is to be once that is done.
    private var chosen: [UUID: Choice] = [:]
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    public init() {}

    public func isFiling(_ id: UUID) -> Bool { chosen[id] != nil }

    /// What the driver last chose for the entry: what it is filed under, or soon will be.
    public func configuration(of entry: LogbookEntry) -> String? {
        if let choice = chosen[entry.id] { return choice.configuration }
        return entry.configuration
    }

    /// Whether a change of the entry's configuration takes its turn here: it may be timed by its circuit's line,
    /// or another change of it is under way.
    public func takes(_ entry: LogbookEntry) -> Bool { isFiling(entry.id) || entry.mayBeTimedByItsCircuit }

    /// Has `file` file session `id` under `configuration`, after the change under way if there is one, and only
    /// if nothing else is chosen by then.
    public func choose(_ configuration: String?, for id: UUID, file: @escaping (String?) async -> Void) {
        let isFiling = isFiling(id)
        chosen[id] = Choice(configuration: configuration)
        guard !isFiling else { return }
        tasks[id] = Task {
            while let next = chosen[id] {
                await file(next.configuration)
                if chosen[id] == next { chosen[id] = nil }
            }
            tasks[id] = nil
        }
    }

    /// What is written at once of an edited entry: everything but a configuration that takes its turn here, for
    /// which `file` is asked. `nil` when that was all.
    public func take(
        _ edited: LogbookEntry, over latest: LogbookEntry, file: @escaping (String?) async -> Void
    ) -> LogbookEntry? {
        var fields = edited.keepingReading(of: latest).keepingLineUps(of: latest)
        guard fields.configuration != latest.configuration, takes(latest) else { return fields }
        choose(fields.configuration, for: latest.id, file: file)
        fields.configuration = latest.configuration
        return fields == latest ? nil : fields
    }

    /// Returns when nothing is being filed.
    public func finished() async {
        while let task = tasks.values.first { await task.value }
    }
}
