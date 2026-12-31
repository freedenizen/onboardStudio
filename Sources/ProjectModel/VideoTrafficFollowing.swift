import Foundation
import TelemetryKit

/// The corners marked as traffic, or driven under a flag, in a video of a session (#937). They are marked on the
/// session in the Logbook; the video keeps a copy, as it does of the laps (#934), so its file alone draws what it did.
extension Project {
    /// The Logbook's session whose traffic marks the data file `input` is read with; `nil` for one read with
    /// the project's own: a file that is no session's, or that was in the video before, or was relinked to another.
    public func marksSession(of input: InputID) -> UUID? {
        guard let settings = self.input(input)?.dataSettings, !settings.legacyOwnTraffic, !settings.mappingDetached
        else { return nil }
        return settings.logbookEntryID
    }

    /// The marks `input` is read with: the copy of its session's, or the project's own.
    public func traffic(for input: InputID) -> [TrafficSpan] {
        let own = coaching?.traffic(for: input) ?? []
        guard own.isEmpty, marksSession(of: input) != nil else { return own }
        return self.input(input)?.dataSettings?.sessionTraffic ?? []
    }

    /// Takes the marks of its session for every data file that reads them. `marked` is asked for a session of the
    /// Logbook, and gives `nil` for one it does not have: the file keeps its copy. Returns the files whose marks are
    /// others now.
    ///
    /// It is no step of Undo, as with the laps: the marks are the session's, and Coaching's Undo takes them back. A
    /// file with marks made in the video, before the Logbook had its session, goes on with those.
    public mutating func followTraffic(_ marked: (UUID) -> [TrafficSpan]?) -> [InputID] {
        var changes: [InputID] = []
        for index in inputs.indices {
            let id = inputs[index].id
            guard let now = marksSession(of: id).flatMap(marked) else { continue }
            if coaching?.traffic(for: id).isEmpty == false {
                inputs[index].changeDataSettings { $0.legacyOwnTraffic = true }
            } else if inputs[index].dataSettings?.sessionTraffic != now {
                inputs[index].changeDataSettings { $0.sessionTraffic = now }
                changes.append(id)
            }
        }
        return changes
    }
}

extension LogbookEntry {
    /// The corners marked on the session in Coaching.
    public var traffic: [TrafficSpan] { coaching?.traffic(for: InputID(id)) ?? [] }
}
