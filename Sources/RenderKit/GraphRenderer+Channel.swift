import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit

// MARK: - The channel axis (#156)

extension GraphRenderer {
    /// Each series against `xChannel` over the last `window` seconds, as a trail ending at now.
    func channelLayout(now: Double, sampler: TelemetrySampler, pointBudget: Int) -> Layout {
        let times = linspace(now - max(params.window, 0.1), now, pointBudget)
        var traces: [Trace] = []
        if let xRole = ChannelValue.role(params.xChannel) {
            for (index, series) in params.series.enumerated() {
                var trace = Trace(
                    points: [], color: series.color, lineWidth: series.lineWidth, isGhost: false, seriesIndex: index)
                trace.fades = true
                // Whether the last moment, now, had a reading (#780).
                var readsNow = true
                if let role = ChannelValue.role(series.channel), sampler.session[xRole] != nil,
                    sampler.session[role] != nil
                {
                    var broken = false
                    for t in times {
                        guard let x = sampler.value(of: xRole, at: t), let y = sampler.value(of: role, at: t) else {
                            // No reading here (#780): the trail breaks rather than joining across it.
                            broken = !trace.points.isEmpty
                            readsNow = false
                            continue
                        }
                        if broken {
                            trace.breaks.append(trace.points.count)
                            broken = false
                        }
                        readsNow = true
                        trace.points.append(
                            CGPoint(
                                x: context.units.value(x, of: params.xChannel),
                                y: context.units.value(y, of: series.channel)))
                    }
                }
                if readsNow {
                    trace.cursor = trace.points.last
                } else {
                    trace.noReadingNow = true
                }
                traces.append(trace)
            }
        }
        return layout(xRange: horizontalRange(of: traces), traces: traces)
    }

    /// The channel axis's fixed or fitted range, fitted like the vertical one.
    func horizontalRange(of traces: [Trace]) -> ClosedRange<Double> {
        var low = params.xMinValue ?? .infinity
        var high = params.xMaxValue ?? -.infinity
        if params.xMinValue == nil || params.xMaxValue == nil {
            for trace in traces {
                for p in trace.points {
                    if params.xMinValue == nil { low = min(low, p.x) }
                    if params.xMaxValue == nil { high = max(high, p.x) }
                }
            }
            if !low.isFinite { low = 0 }
            if !high.isFinite { high = 1 }
            if high - low < 0.000_001 {
                low -= 0.5
                high += 0.5
            } else {
                let pad = (high - low) * 0.05
                if params.xMinValue == nil { low -= pad }
                if params.xMaxValue == nil { high += pad }
            }
        }
        return low...max(high, low + 0.000_001)
    }

    /// A line that fades out towards its oldest point, one segment at a time.
    func drawTrail(
        _ points: [CGPoint], breaks: [Int] = [], color: RGBAColor, lineWidth: Double, in cg: CGContext, plot: Plot
    ) {
        cg.setLineWidth(max(1, lineWidth * plot.scale))
        cg.setLineCap(.round)
        let last = Double(points.count - 1)
        for index in 1..<points.count where !breaks.contains(index) {
            var faded = color
            faded.alpha *= 0.1 + 0.9 * Double(index) / last
            cg.setStrokeColor(faded.cgColor)
            cg.move(to: points[index - 1])
            cg.addLine(to: points[index])
            cg.strokePath()
        }
    }
}
