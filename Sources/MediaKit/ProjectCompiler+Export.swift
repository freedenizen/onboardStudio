import Foundation
import ProjectModel
import TelemetryKit

extension ProjectCompiler.LoadedProject {
    /// The data file whose laps an export goes by: the first that has any.
    public var lapsInput: Input? {
        project.dataInputs.first { sessions[$0.id]?.laps.isEmpty == false }
    }

    /// Which laps of now those of an export are that `before` had, the same files with some timed another way (#934);
    /// `nil` where they would be another file's.
    public func exportedLaps(from before: Self) -> LapCarry? {
        guard let input = lapsInput, input.id == before.lapsInput?.id, let was = before.sessions[input.id],
            let now = sessions[input.id]
        else { return nil }
        return LapCarry(from: was, to: now)
    }
}

extension ProjectCompiler {
    // MARK: - Export helpers

    /// The project seconds to export for `range`, or `nil` for everything. Lap ranges use the
    /// first data input that has laps, mapped through that input's sync settings.
    public static func exportRange(_ range: ExportRange, in loaded: LoadedProject, duration: Double)
        -> ClosedRange<Double>?
    {
        switch range {
        case .whole:
            return nil
        case .span(let start, let end):
            let s = min(max(start, 0), duration)
            let e = min(max(end, s), duration)
            return e > s ? s...e : nil
        case .laps(let first, let last):
            if let input = loaded.lapsInput, let session = loaded.sessions[input.id] {
                let laps = session.laps.filter { $0.number >= min(first, last) && $0.number <= max(first, last) }
                guard let start = laps.map(\.start).min() else { return nil }
                let end = laps.compactMap { $0.end ?? session.timeRange?.upperBound }.max() ?? start
                let s = min(max(input.sync.projectTime(forInputTime: start), 0), duration)
                let e = min(max(input.sync.projectTime(forInputTime: end), s), duration)
                return e > s ? s...e : nil
            }
            return nil
        case .eachLap:
            // Several files, not one range: `lapExports(_:in:duration:)` says which. As one range
            // it is the span from the first kept lap to the last.
            let laps = lapExports(range, in: loaded, duration: duration)
            guard let first = laps.first, let last = laps.last else { return nil }
            return first.range.lowerBound...last.range.upperBound
        case .eachCorner:
            // Likewise several files (#326); as one range, the span from the earliest clip to the
            // latest, which is the lap's corners in order.
            let corners = cornerExports(range, in: loaded, duration: duration)
            guard let start = corners.map(\.range.lowerBound).min(), let end = corners.map(\.range.upperBound).max()
            else { return nil }
            return start...end
        }
    }

    /// The composition to hand to the exporter: overlay-only exports drop the video layers and
    /// clear to the key colour or to transparent.
    public static func prepareForExport(_ compiled: CompiledComposition, settings: ExportSettings)
        -> CompiledComposition
    {
        switch settings.background {
        case .video: return compiled
        case .keyColor(let color): return compiled.overlayOnly(background: color)
        case .transparent: return compiled.overlayOnly(background: RGBAColor(red: 0, green: 0, blue: 0, alpha: 0))
        }
    }
}
