import Foundation
import ProjectModel
import TelemetryKit

/// Lining a clip up beside the picture, the traces and the map (#929).
extension LapAnalysisModel {
    /// The session the clip is lined up with, as read.
    var lineUpSession: TelemetrySession? { lineUp == nil ? nil : groups.first(where: \.isHome)?.session }

    /// Where the clip is on that session's clock; `nil` while nothing places it.
    var lineUpSpan: ClosedRange<Double>? { lineUpSession.flatMap { lineUp?.clip?.span(in: $0) } }

    /// Shows the session with the line-up controls under the picture.
    func beginLineUp(of entry: LogbookEntry, clip: UUID?) {
        show(entry: entry)
        lineUp?.stopMatching()
        lineUp = ClipLineUpControl(entryID: entry.id, clip: clip)
        picture.stop()
        refreshFootage()
        settleLineUp()
    }

    func endLineUp() {
        lineUp?.stopMatching()
        lineUp = nil
        refreshFootage()
    }

    /// Another of the session's clips.
    func lineUpClip(_ id: UUID) {
        lineUp?.choose(id)
        refreshFootage()
        settleLineUp()
    }

    /// The home session's laps to show for where the clip is, by number; `nil` when lining up has
    /// no say: it is not under way, or nothing places the clip.
    func lineUpLaps(keeping chosen: [Int]) -> [Int]? {
        guard let lineUp, let span = lineUpSpan, let home = groups.first(where: \.isHome), let session = home.session
        else { return nil }
        let numbers = Set(home.choices.map(\.number))
        let laps = session.laps.filter { numbers.contains($0.number) }
        return lineUp.hasSettled
            ? LineUpLaps.moved(laps, chosen: chosen, clip: span)
            : LineUpLaps.opening(laps, chosen: chosen, clip: span)
    }

    /// Once the clip has a place, laps it shows, with the cursor where it shows them. Moved off the
    /// laps on show, it takes the view with it.
    func settleLineUp() {
        guard let lineUp, analysis != nil, !isBuilding else { return }
        guard lineUpSpan != nil else {
            lineUp.hasSettled = false
            return
        }
        let shown = chosenHomeLaps
        let wanted = lineUpLaps(keeping: shown) ?? shown
        let opening = !lineUp.hasSettled
        lineUp.hasSettled = true
        if wanted != shown {
            choose(wanted)
        } else if opening || cursor == nil {
            placeLineUpCursor()
        }
    }

    /// The home session's laps among those chosen, in order.
    private var chosenHomeLaps: [Int] {
        guard let home = groups.first(where: \.isHome) else { return [] }
        return chosen.compactMap { id in home.choices.first { $0.id == id }?.number }
    }

    /// Whether the clip shows the place the cursor is at, on the lap whose picture is up.
    var clipShowsCursor: Bool {
        guard let span = lineUpSpan, let analysis, let trace = lineUpTraces.first(where: { $0.id == picture.trace })
        else { return false }
        return span.contains(analysis.sessionTime(trace, at: cursor ?? 0))
    }

    /// The traces of the session the clip belongs to.
    private var lineUpTraces: [LapAnalysis.Trace] {
        analysis?.traces.filter { builtPicks.indices.contains($0.id) && builtPicks[$0.id].isHome } ?? []
    }

    /// The cursor on a place the clip shows, unless it is on one already.
    func placeLineUpCursor() {
        guard let span = lineUpSpan, cursor == nil || !clipShowsCursor else { return }
        let traces = lineUpTraces
        for trace in traces.filter({ $0.id == picture.trace }) + traces {
            let window = trace.profile.window
            guard let time = LineUpLaps.firstPlace(on: window.start...window.end, clip: span) else { continue }
            picture.trace = trace.id
            cursor = trace.profile.distance(atElapsed: time - window.start) / trace.scale
            showPicture()
            return
        }
    }

    /// Stops the picture; while a clip is lined up, on the very frame of the cursor.
    func pausePicture() {
        picture.stop()
        if lineUp != nil { showPicture() }
    }
}
