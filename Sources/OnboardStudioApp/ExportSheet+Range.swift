import SwiftUI

// MARK: - The range chosen last (#759)

/// What the Range section was set to when the export sheet closed, so that it opens on it again.
struct ExportRangeChoice: Equatable {
    var mode: String
    var spanStart: Double
    var spanEnd: Double
    var firstLap: Int
    var lastLap: Int
    var completeLapsOnly: Bool
    var skipSlowLaps: Bool
    var slowLapPercent: Int
    var onlyOpportunityCorners: Bool
    var cornerRetime: CornerRetimeChoice
    /// In to out as it was marked then: one marked since is what the user means to export now (#230).
    var inOut: ClosedRange<Double>?
}

extension ExportSheet {
    func rememberRange() {
        editor.exportRangeChoice = ExportRangeChoice(
            mode: rangeMode, spanStart: spanStart, spanEnd: spanEnd, firstLap: firstLap, lastLap: lastLap,
            completeLapsOnly: completeLapsOnly, skipSlowLaps: skipSlowLaps, slowLapPercent: slowLapPercent,
            onlyOpportunityCorners: onlyOpportunityCorners, cornerRetime: cornerRetime,
            inOut: editor.inOutRange)
    }

    /// The remembered range, where it still exists: in to out only while one is marked, laps only
    /// while the data has them (and held to the laps it has), a span only while it is one inside
    /// the project. Otherwise the sheet keeps the range it would have opened on, and so it does when
    /// an In and Out have been marked since.
    func restore(_ choice: ExportRangeChoice) {
        if let marked = editor.inOutRange, marked != choice.inOut { return }
        switch choice.mode {
        case "inout":
            guard editor.inOutRange != nil else { return }
        case "laps", "eachLap", "eachCorner":
            guard lapCount > 0 else { return }
        case "span":
            let end = min(choice.spanEnd, editor.duration)
            guard choice.spanStart >= 0, end > choice.spanStart else { return }
            spanStart = choice.spanStart
            spanEnd = end
        default:
            break
        }
        rangeMode = choice.mode
        switch choice.mode {
        case "laps":
            firstLap = min(max(choice.firstLap, lapNumbers.lowerBound), lapNumbers.upperBound)
            lastLap = min(max(choice.lastLap, firstLap), lapNumbers.upperBound)
        case "eachLap":
            completeLapsOnly = choice.completeLapsOnly
            skipSlowLaps = choice.skipSlowLaps
            slowLapPercent = choice.slowLapPercent
        case "eachCorner":
            onlyOpportunityCorners = choice.onlyOpportunityCorners
            cornerRetime = choice.cornerRetime
        default:
            break
        }
    }
}
