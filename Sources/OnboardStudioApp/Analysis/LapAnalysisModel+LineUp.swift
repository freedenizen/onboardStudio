import Foundation
import ProjectModel
import TelemetryKit

/// Lining a clip up beside the picture, the traces and the map (#929).
extension LapAnalysisModel {
    /// The session the clip is lined up with, as read.
    var lineUpSession: TelemetrySession? { lineUp == nil ? nil : groups.first(where: \.isHome)?.session }

    /// Where the clip is on that session's clock; `nil` while nothing places it.
    var lineUpSpan: ClosedRange<Double>? {
        lineUpSession.flatMap { lineUp?.clip?.span(in: $0, fileLength: lineUp?.fileLength) }
    }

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

    /// The clip's file asked, and its picture looked for with what it says. Looked for `again` on the
    /// way back to the app, which nobody asked for, it mounts no disk and asks for no password (#971).
    func readLineUpFile(again: Bool = false) async {
        await lineUp?.readFile(mounting: !again)
        // Looking for the picture of a file still not there would mount what it is on.
        if again, lineUp?.frameRate == .fileMissing { return }
        refreshFootage()
    }

    /// The laps to open on for where the clip is, by number, `chosen` being the view's own; `nil`
    /// when lining up has no say: it is not under way, or nothing places the clip.
    func openLineUp(on chosen: [Int]) -> [Int]? {
        guard let lineUp, let span = lineUpSpan else { return nil }
        lineUp.settledSpan = span
        lineUp.wantsCursor = true
        return LineUpLaps.opening(homeLaps, chosen: chosen, clip: span)
    }

    /// Follows the clip once it has a place, and each time it is moved: laps it shows, with the cursor
    /// where it shows them. The driver's own change of laps is left as they made it.
    func settleLineUp() {
        guard let lineUp, analysis != nil, !isBuilding else { return }
        guard let span = lineUpSpan else {
            lineUp.settledSpan = nil
            return
        }
        if lineUp.settledSpan != span {
            let shown = chosenHomeLaps
            let wanted: [Int]
            if let before = lineUp.settledSpan {
                wanted = LineUpLaps.moved(homeLaps, chosen: shown, from: before, to: span)
                lineUp.settledSpan = span
            } else {
                wanted = openLineUp(on: shown) ?? shown
            }
            if wanted != shown {
                lineUp.wantsCursor = true
                changeHomeLaps(to: wanted)
                return
            }
        }
        // Other laps of the driver's leave no cursor: it needs a place only when the picture up, which
        // may be another session's, has nothing where the lap begins.
        guard lineUp.wantsCursor || (cursor == nil && !pictureShowsCursor) else { return }
        lineUp.wantsCursor = false
        placeLineUpCursor()
    }

    /// The home session's laps on offer.
    private var homeLaps: [Lap] {
        guard let home = groups.first(where: \.isHome), let session = home.session else { return [] }
        let numbers = Set(home.choices.map(\.number))
        return session.laps.filter { numbers.contains($0.number) }
    }

    /// Other laps of the home session in place of those chosen, any other session's staying.
    private func changeHomeLaps(to numbers: [Int]) {
        guard let home = groups.first(where: \.isHome) else { return }
        let ids = numbers.compactMap { number in home.choices.first { $0.number == number }?.id }
        choose(
            ids: LineUpLaps.replacing(
                Set(home.choices.map(\.id)), with: ids, in: chosen, limit: LapAnalysis.maximumLaps))
    }

    /// The home session's laps among those chosen, in order.
    private var chosenHomeLaps: [Int] {
        guard let home = groups.first(where: \.isHome) else { return [] }
        return chosen.compactMap { id in home.choices.first { $0.id == id }?.number }
    }

    /// Whether the picture up has the place the cursor is at: the clip's, or another session's lap's.
    var pictureShowsCursor: Bool {
        guard let analysis, let pictured else { return false }
        return pictured.footage.time(analysis.sessionTime(pictured.trace, at: cursor ?? 0)) != nil
    }

    /// The files of the pictured lap's clip that have the cursor's place and cannot be found, by name (#1086).
    var filesMissingAtCursor: [String]? {
        guard let analysis, let pictured else { return nil }
        return pictured.footage.missingFiles(at: analysis.sessionTime(pictured.trace, at: cursor ?? 0))
    }

    /// Whether the clip being lined up shows the cursor's place, on the lap whose picture is up.
    private var clipShowsCursor: Bool {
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

    /// Why the laps of the session being lined up have no picture, when lining up knows better than
    /// the Logbook does: `.some(nil)` for nothing to say, `nil` when it has no say.
    func lineUpMissingPicture(of entry: LogbookEntry) -> MissingPicture?? {
        guard let lineUp, lineUp.entryID == entry.id, let clip = lineUp.clip, let session = lineUpSession else {
            return nil
        }
        // The controls say themselves that nothing places the clip yet.
        if clip.placement(in: entry, session) == .notLinedUp { return .some(nil) }
        if lineUp.frameRate == .fileMissing { return .notFound }
        guard clip.durationSeconds == nil, lineUp.fileLength == nil else { return nil }
        return lineUp.frameRate == nil ? .some(nil) : .lengthUnknown
    }
}

// MARK: - What the driver does

/// What the controls under the picture and Session ▸ Clip Line-Up both do (#929).
enum LineUpAction: Hashable {
    case move(LineUpStep, LineUpStep.Direction)
    case placeAtStart, match, clear
}

extension LapAnalysisModel {
    func canLineUp(_ action: LineUpAction) -> Bool {
        guard let lineUp, lineUp.matching == nil, let session = lineUpSession, let entry = lineUp.entry,
            let clip = lineUp.clip
        else { return false }
        let placement = clip.placement(in: entry, session)
        guard placement != .ownSession else { return false }
        switch action {
        case .move(let step, let way):
            return placement != .notLinedUp
                && step.seconds(way, frameRate: lineUp.frameRate?.framesPerSecond) != nil
        case .placeAtStart: return placement == .notLinedUp
        case .match:
            if case .working = ClipLineUps.shared.states[clip.id]?.state { return false }
            return lineUp.frameRate != .fileMissing
        case .clear: return clip.lineUp?.origin == .byHand
        }
    }

    func lineUp(_ action: LineUpAction, undo: UndoManager?) {
        guard canLineUp(action), let lineUp, let session = lineUpSession else { return }
        switch action {
        case .move(let step, let way): lineUp.move(step, way, in: session, undo: undo)
        case .placeAtStart: lineUp.placeAtStart(of: session, undo: undo)
        case .match: lineUp.match(in: session, undo: undo)
        case .clear: lineUp.clear(undo: undo)
        }
    }
}
