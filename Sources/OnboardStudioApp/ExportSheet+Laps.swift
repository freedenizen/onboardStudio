import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// A lap range offers every lap with its time and starts on the best one (#467).
extension ExportSheet {
    var lapCount: Int { lapSession?.laps.listed.count ?? 0 }
    /// Whether the data file is timed in runs (#552), which is what every "lap" here then says.
    var areRuns: Bool { lapSession?.laps.areRuns ?? false }
    var lapNumbers: ClosedRange<Int> {
        let numbers = lapSession?.laps.listed.map(\.number) ?? []
        return (numbers.min() ?? 0)...(numbers.max() ?? 0)
    }

    /// The fastest complete lap, as the Logbook counts it.
    var bestLapNumber: Int? { lapSession.flatMap { SessionStats(session: $0).bestLap?.number } }

    /// Every lap of the data file with its time, the best one marked (#467).
    @ViewBuilder var lapChoices: some View {
        let best = bestLapNumber
        ForEach(lapSession?.laps.listed ?? [], id: \.number) { lap in
            Text(Self.lapTitle(lap, isBest: lap.number == best)).tag(lap.number)
        }
    }

    /// "Lap 7 · 1:42.31 (best)", "Lap 0 · 0:58.20 (partial)", "Run 3 · 0:51.08 (DNF)".
    static func lapTitle(_ lap: Lap, isBest: Bool) -> String {
        let time = lap.duration.map { TimeParsing.lapTimeString($0) } ?? "—"
        let unfinished = lap.kind == .run ? " (DNF)" : " (partial)"
        let note = isBest ? " (best)" : lap.isComplete ? "" : unfinished
        return "\(lap.title) · \(time)\(note)"
    }

    /// A lap range starts on the best lap, not lap 1, unless the project saved one, and is held to
    /// the laps there are (#467).
    func startLapRange() {
        var savedLaps = false
        if case .laps = settings.range { savedLaps = true }
        if !savedLaps, let best = bestLapNumber {
            firstLap = best
            lastLap = best
        }
        firstLap = min(max(firstLap, lapNumbers.lowerBound), lapNumbers.upperBound)
        lastLap = min(max(lastLap, firstLap), lapNumbers.upperBound)
    }
}

// MARK: - Every lap (#150)

extension ExportSheet {
    /// The laps the current options keep, as the files they will become.
    var lapExports: [LapExport] {
        guard let loaded = editor.loadedForExport else { return [] }
        return ProjectCompiler.lapExports(finalSettings.range, in: loaded, duration: editor.duration)
    }

}

extension ExportSheet {
    @ViewBuilder var eachLapOptions: some View {
        Toggle(areRuns ? "Finished runs only" : "Complete laps only", isOn: $completeLapsOnly)
            .accessibilityIdentifier("export.completeLapsOnly")
            .help(
                areRuns
                    ? "Leave out the runs that did not reach the finish"
                    : "Leave out the out-lap and the in-lap, which do not start or end at the line")
        Toggle(areRuns ? "Skip slow runs" : "Skip slow laps", isOn: $skipSlowLaps)
            .accessibilityIdentifier("export.skipSlowLaps")
            .help(
                areRuns
                    ? "Leave out the runs slower than the best run by more than this"
                    : "Leave out cool-down and traffic laps: those slower than the best lap by more than this")
        if skipSlowLaps {
            Stepper("Slower than the best by more than \(slowLapPercent) %", value: $slowLapPercent, in: 1...50)
        }
        let laps = lapExports
        Text(
            laps.isEmpty
                ? "No \(areRuns ? "runs" : "laps") match; nothing would be written."
                : "Writes \(laps.count) \(laps.count == 1 ? "file" : "files"): "
                    + laps.map(\.title).joined(separator: ", ") + "."
        )
        .font(.caption).foregroundStyle(.secondary)
        .accessibilityIdentifier("export.lapFiles")
    }
}
