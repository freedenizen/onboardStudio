import MediaKit
import ProjectModel
import TelemetryKit

// The corners marked as traffic on a session are left out in the videos of it (#937).
extension EditorModel {
    /// Takes the marks its session has now for every data file that reads them, before they are drawn with. Returns
    /// whether anything changed, which starts a compile of its own. As with the laps it is no step of Undo, and leaves
    /// the document clean where it has them already.
    ///
    /// Asked at the start of every compile, and one is owed after whatever changed during the last: a mark taken back
    /// while the picture was being made with it does not stay there.
    func followTraffic() -> Bool {
        let before = document.project
        var after = before
        let changes = after.followTraffic { logbookEntry($0)?.traffic }
        guard after != before else { return false }
        document.apply(nil, name: "Follow the Session's Marks") { $0 = after }
        if !changes.isEmpty {
            if !following.added.clips(saves: document.saves).isSuperset(of: changes) { mapping.owesEditedMark = true }
            statusMessage = "The corners this video leaves out are those marked on its session now."
        }
        syncFromDocument()
        return true
    }

    /// The marks of each data file's session, for `LogbookFollower` to tell when they are others.
    var trafficDue: [InputID: [TrafficSpan]] {
        let marked = project.dataInputs.map(\.id).compactMap { id in
            project.marksSession(of: id).flatMap(logbookEntry).map { (id, $0.traffic) }
        }
        return Dictionary(marked) { first, _ in first }
    }

    /// A corner was marked in Coaching, or a mark taken back: what the picture says of the laps is worked out again.
    func logbookTrafficChanged() {
        var now = document.project
        if !now.followTraffic({ logbookEntry($0)?.traffic }).isEmpty { scheduleCompile() }
    }
}
