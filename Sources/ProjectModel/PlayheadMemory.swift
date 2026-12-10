import Foundation

/// Where each project's playhead was left, kept beside the projects rather than in them (#820): a
/// reopened project came back at its start. It is view state, as a window's size is: it changes
/// nothing a project renders, and moving the playhead never marks a project edited, so it is not
/// in `project.json`. Kept by the file's path, for the `limit` projects used last.
public struct PlayheadMemory: Sendable {
    /// The app's own, in its preferences.
    public static let app = PlayheadMemory(suiteName: nil)

    private let suiteName: String?
    private let key: String
    private let limit: Int

    /// `suiteName` names the defaults it keeps them in (`nil`, the app's own).
    public init(suiteName: String?, key: String = "projectPlayheads", limit: Int = 100) {
        self.suiteName = suiteName
        self.key = key
        self.limit = limit
    }

    private var defaults: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    /// Seconds into the project's timeline, if it was left anywhere but its start.
    public func time(for project: URL) -> Double? {
        let path = Self.path(of: project)
        return stored().first { $0.path == path }?.time
    }

    /// Remembers where the playhead is: first among the projects, so the oldest are let go.
    /// At the start, or at a time that is not a number, the project is forgotten instead.
    public func remember(_ time: Double, for project: URL) {
        let path = Self.path(of: project)
        var list = stored().filter { $0.path != path }
        if time.isFinite, time >= Self.startTolerance { list.insert((path, time), at: 0) }
        if list.count > limit { list.removeLast(list.count - limit) }
        defaults.set(list.map { ["path": $0.path, "time": $0.time] as [String: Any] }, forKey: key)
    }

    /// Closer to the start than this is the start.
    public static let startTolerance = 0.05

    private func stored() -> [(path: String, time: Double)] {
        let raw = defaults.array(forKey: key) as? [[String: Any]] ?? []
        return raw.compactMap { item in
            guard let path = item["path"] as? String, let time = item["time"] as? Double, time.isFinite else {
                return nil
            }
            return (path, time)
        }
    }

    private static func path(of url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
}
