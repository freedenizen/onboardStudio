import Foundation
import TelemetryKit

/// Which lap a number stands for once a data file's laps are timed another way (#934): the one that has the middle
/// of the lap it stood for, as a lap that was left out is found again (`LapMark`).
public struct LapCarry: Sendable {
    private let old: [Lap]
    private let new: [Lap]
    private let best: Int?

    public init(from old: TelemetrySession, to new: TelemetrySession) {
        (self.old, self.new) = (old.laps.listed, new.laps.listed)
        best = LapDeltas.sessionBest(in: new)?.number
    }

    /// `nil` where there is no such lap any more: it was driven before the line was first crossed, or the number
    /// stood for none. A whole lap is never a part of one now, such as the way out of the pits.
    public func number(of lap: Int) -> Int? {
        guard let was = old.first(where: { $0.number == lap }) else { return nil }
        let middle = LapMark(lap: was, reason: .other).time
        return new.first { $0.contains(middle) && ($0.isComplete || !was.isComplete) }?.number
    }

    /// For what has to name a lap: the best, where the one it named is not there any more; `nil` where there is
    /// no whole lap now.
    func numberOrBest(of lap: Int) -> Int? { number(of: lap) ?? best }

    /// The laps from `first` to `last` as they are numbered now, of those that are still there; `nil` for none.
    public func range(from first: Int, to last: Int) -> ClosedRange<Int>? {
        let still = old.map(\.number).filter { (min(first, last)...max(first, last)).contains($0) }
            .compactMap(number(of:))
        guard let low = still.min(), let high = still.max() else { return nil }
        return low...high
    }
}

extension Project {
    /// Whether the video names a lap of `input` by its number: the lap coached, the one it is coached against,
    /// a side of Compare Laps, or the laps it was exported from. Those are the laps `carryLaps(of:by:)` and
    /// `carryExportedLaps(by:)` carry over. Which file's laps an export is of shows only once the files are read: a range
    /// of laps may be of any.
    public func namesLap(of input: InputID) -> Bool {
        if case .laps = export.range { return true }
        if let coaching {
            switch coaching.reference {
            case .lap where coaching.dataInputID == input: return true
            case .otherInput(input, _): return true
            default: break
            }
            if coaching.dataInputID == input, coaching.lap != nil { return true }
        }
        guard let lapComparison else { return false }
        return lapComparison.lap.dataInputID == input || lapComparison.comparedLap.dataInputID == input
    }

    /// Has the video name the laps of `input` as they are numbered now. A lap that is not there any more is no
    /// lap coached, and the best one where the video is read against it or compares it. A lap of another
    /// session of the Logbook is named by the number that session has it under, which nothing here can carry over.
    public mutating func carryLaps(of input: InputID, by carry: LapCarry) {
        if var coaching {
            if coaching.dataInputID == input {
                coaching.lap = coaching.lap.flatMap(carry.number(of:))
                if case .lap(let number) = coaching.reference {
                    coaching.reference = carry.number(of: number).map { .lap($0) } ?? .sessionBest
                }
            }
            if case .otherInput(input, let number) = coaching.reference {
                coaching.reference =
                    carry.numberOrBest(of: number).map { .otherInput(dataInputID: input, lap: $0) } ?? .sessionBest
            }
            self.coaching = coaching
        }
        if var comparison = lapComparison {
            for side in [\LapComparisonSettings.lap, \.comparedLap] where comparison[keyPath: side].dataInputID == input
            {
                // With no whole lap left there is nothing to compare.
                guard let lap = carry.numberOrBest(of: comparison[keyPath: side].lap) else {
                    lapComparison = nil
                    return
                }
                comparison[keyPath: side].lap = lap
            }
            lapComparison = comparison
        }
    }

    /// Has an export of a range of laps be of the same ones, by `carry` of the file whose laps they are; `nil` where
    /// another file's would be counted now. With none of them left it is of the whole project, as a new one.
    public mutating func carryExportedLaps(by carry: LapCarry?) {
        guard case .laps(let first, let last) = export.range else { return }
        export.range =
            carry?.range(from: first, to: last).map { .laps(first: $0.lowerBound, last: $0.upperBound) } ?? .whole
    }
}
