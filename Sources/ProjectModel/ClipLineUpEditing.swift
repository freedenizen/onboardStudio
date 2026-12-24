import Foundation
import TelemetryKit

/// One press of the Logbook's line-up controls (#929): how far it moves the clip on its session's
/// clock.
public enum LineUpStep: String, CaseIterable, Sendable {
    case second, tenth, frame

    public enum Direction: String, CaseIterable, Sendable {
        case earlier, later
        public var title: String { self == .earlier ? "Earlier" : "Later" }
    }

    /// What `LogbookModel.nudgeLineUp` is given: positive when the clip starts later. `nil` for a
    /// frame of a clip whose frame rate is not known.
    public func seconds(_ direction: Direction, frameRate: Double?) -> Double? {
        let size: Double
        switch self {
        case .second: size = 1
        case .tenth: size = 0.1
        case .frame:
            guard let frameRate, frameRate.isFinite, frameRate > 0 else { return nil }
            size = SyncWizard.frameStep(frameRate: frameRate)
        }
        return direction == .earlier ? -size : size
    }

    /// On the button, beside a row's Earlier or Later.
    public var title: String {
        switch self {
        case .second: "1 s"
        case .tenth: "0.1 s"
        case .frame: "1 Frame"
        }
    }

    /// The button's name read on its own: "Move Clip 1 Second Later".
    public func label(_ direction: Direction) -> String {
        let size =
            switch self {
            case .second: "1 Second"
            case .tenth: "a Tenth of a Second"
            case .frame: "1 Frame"
            }
        return "Move Clip \(size) \(direction.title)"
    }
}

// MARK: - What the Logbook says of a clip's place

extension ClipRecord.Placement {
    /// `phrase` standing on its own, as a session's detail shows it: "Lined up by hand".
    public var sentence: String { phrase.prefix(1).uppercased() + phrase.dropFirst() }
}

extension ClipRecord {
    /// How the clip would be placed with the driver's line-up taken away; `nil` when it has none.
    public func placementOnceCleared(in entry: LogbookEntry, _ session: TelemetrySession? = nil) -> Placement? {
        var cleared = self
        guard cleared.clearLineUpByHand() else { return nil }
        return cleared.placement(in: entry, session)
    }

    /// How the clip is lined up with its session, and for one set by hand what Clear Line-Up goes
    /// back to: a clip the camera's clock had placed goes back to it.
    public func lineUpSummary(in entry: LogbookEntry, _ session: TelemetrySession? = nil) -> String {
        let now = placement(in: entry, session).sentence + "."
        guard let after = placementOnceCleared(in: entry, session) else { return now }
        switch after {
        case .byClock(Placement.fileDate): return now + " Clear Line-Up goes back to the file's date."
        case .byClock: return now + " Clear Line-Up goes back to the camera's clock."
        case _ where isMatchedWithoutClock:
            return now + " Clear Line-Up matches its sound and movement again."
        default: return now + " Without it, nothing lines the clip up."
        }
    }

    /// Where the clip starts, as a driver reads a session: "Starts 1:23.450 into the session".
    /// `nil` when nothing places it.
    public func startSummary(in session: TelemetrySession) -> String? {
        guard let sessionID, let start = start(inSession: sessionID, session), let began = session.timeRange?.lowerBound
        else { return nil }
        // To the millisecond shown, so a hair under nought is not "before".
        let into = ((start - began) * 1000).rounded() / 1000
        let time = TimeParsing.lapTimeString(abs(into), decimals: 3)
        return into < 0 ? "Starts \(time) before the session" : "Starts \(time) into the session"
    }

    /// The stretch of its session's clock the clip shows; `nil` when nothing places it or its
    /// length is not known. `fileLength` is its file's, for a clip added without one.
    public func span(in session: TelemetrySession, fileLength: Double? = nil) -> ClosedRange<Double>? {
        guard let sessionID, let start = start(inSession: sessionID, session),
            let length = durationSeconds ?? fileLength, length.isFinite, length > 0
        else { return nil }
        return start...(start + length)
    }

    /// Where Place at Session Start puts a clip nothing places yet: the session's first moment.
    public static func startOfSession(_ session: TelemetrySession) -> Double? { session.timeRange?.lowerBound }
}

// MARK: - The laps to line a clip up against

/// Which of a session's laps the Analysis view shows while a clip is lined up (#929). It opens on
/// the session's quickest two, which the clip need not have filmed: then there was no picture to
/// line up at all.
public enum LineUpLaps {
    /// The laps to open on: those already `chosen` when the clip shows one of them whole, else the
    /// quickest two it shows whole, else the one it shows most of, else those chosen.
    public static func opening(_ laps: [Lap], chosen: [Int], clip: ClosedRange<Double>) -> [Int] {
        let whole = laps.filter { lap in lap.end.map { clip.contains(lap.start) && clip.contains($0) } ?? false }
        if whole.contains(where: { chosen.contains($0.number) }) { return chosen }
        if !whole.isEmpty {
            return whole.sorted { ($0.duration ?? .infinity) < ($1.duration ?? .infinity) }.prefix(2).map(\.number)
        }
        let most = laps.max { shown(of: $0, clip) < shown(of: $1, clip) }
        guard let most, shown(of: most, clip) > 0 else { return chosen }
        return [most.number]
    }

    /// The laps once the clip has been moved from `before` to `clip`: they change only when the move
    /// took the clip off all of them. Laps the clip did not show before either are ones the driver
    /// ticked, perhaps to move the clip onto, and none ticked is their choice too. Only from a place
    /// where the clip showed no lap at all is it as on opening.
    public static func moved(
        _ laps: [Lap], chosen: [Int], from before: ClosedRange<Double>, to clip: ClosedRange<Double>
    ) -> [Int] {
        let mine = laps.filter { chosen.contains($0.number) }
        guard !mine.isEmpty else { return chosen }
        let showedALap = laps.contains { shown(of: $0, before) > 0 }
        let leftThemAll = mine.contains { shown(of: $0, before) > 0 } && !mine.contains { shown(of: $0, clip) > 0 }
        return leftThemAll || !showedALap ? opening(laps, chosen: chosen, clip: clip) : chosen
    }

    /// `chosen` with the session's own laps, those in `home`, changed for `laps`, and every other
    /// session's kept: beside them, and still the reference when it was. By lap id, `limit` at most.
    public static func replacing(_ home: Set<String>, with laps: [String], in chosen: [String], limit: Int) -> [String]
    {
        let mine = Array(laps.prefix(limit))
        let others = chosen.filter { !home.contains($0) }.prefix(limit - mine.count)
        let othersLead = chosen.first.map { !home.contains($0) } ?? false
        return othersLead ? others + mine : mine + others
    }

    /// The session's second to show first: the lap's start line when the clip shows the whole lap,
    /// else the middle of what it shows of it; `nil` when it shows none.
    public static func firstPlace(on window: ClosedRange<Double>, clip: ClosedRange<Double>) -> Double? {
        let from = max(window.lowerBound, clip.lowerBound)
        let to = min(window.upperBound, clip.upperBound)
        guard from < to else { return nil }
        return from == window.lowerBound && to == window.upperBound ? from : (from + to) / 2
    }

    /// Seconds of the lap in the clip.
    private static func shown(of lap: Lap, _ clip: ClosedRange<Double>) -> Double {
        guard let end = lap.end else { return 0 }
        return max(0, min(end, clip.upperBound) - max(lap.start, clip.lowerBound))
    }
}
