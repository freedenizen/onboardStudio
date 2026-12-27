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
    /// stood for none.
    public func number(of lap: Int) -> Int? {
        guard let was = old.first(where: { $0.number == lap }) else { return nil }
        let middle = LapMark(lap: was, reason: .other).time
        return new.first { $0.contains(middle) }?.number
    }

    /// For what has to name a lap: the best, where the one it named is not there any more.
    func numberOrBest(of lap: Int) -> Int { number(of: lap) ?? best ?? lap }
}

extension Project {
    /// Whether the video names a lap of `input` by its number: the lap coached, the one it is coached against,
    /// or a side of Compare Laps. Those are the laps `carryLaps(of:by:)` carries over.
    public func namesLap(of input: InputID) -> Bool {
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
                coaching.reference = .otherInput(dataInputID: input, lap: carry.numberOrBest(of: number))
            }
            self.coaching = coaching
        }
        if var comparison = lapComparison {
            for side in [\LapComparisonSettings.lap, \.comparedLap] where comparison[keyPath: side].dataInputID == input
            {
                comparison[keyPath: side].lap = carry.numberOrBest(of: comparison[keyPath: side].lap)
            }
            lapComparison = comparison
        }
    }
}
