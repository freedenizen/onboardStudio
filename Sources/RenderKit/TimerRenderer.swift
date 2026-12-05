import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit

/// Lap timer readout: current / last / best lap, session or video time, time of day, or the
/// delta to the best lap or the lap time it projects, with an optional lap number.
public struct TimerRenderer: OverlayDrawing {
    public let context: ObjectContext
    public let params: TimerParams

    public init(context: ObjectContext, params: TimerParams) {
        self.context = context
        self.params = params
    }

    public func draw(in cg: CGContext, size: CGSize, time: Double) {
        let rect = context.rect(in: size)
        guard rect.width > 4, rect.height > 4 else { return }
        cg.setAlpha(context.opacity)
        if params.backgroundColor.alpha > 0 {
            cg.fillRoundedRect(rect, radius: rect.height * 0.15, color: params.backgroundColor.cgColor)
        }
        let sample = context.sample(at: time)
        let readout = self.readout(sample: sample, projectTime: time)
        let label = labelText(sample: sample)
        let padding = rect.height * 0.12
        let labelStyle = context.styled(TextDrawing.Style(pointSize: rect.height * 0.28, color: params.textColor))
        let valueStyle = context.styled(
            TextDrawing.Style.mono(rect.height * 0.5, color: readout.color ?? params.textColor))
        if !label.isEmpty {
            TextDrawing.draw(
                label, at: CGPoint(x: rect.minX + padding, y: rect.minY + padding), style: labelStyle, in: cg)
        }
        let valueSize = TextDrawing.size(of: readout.text, style: valueStyle)
        TextDrawing.draw(
            readout.text, at: CGPoint(x: rect.maxX - padding, y: rect.midY - valueSize.height / 2),
            alignment: .trailing, style: valueStyle, in: cg)
    }

    struct Readout {
        var text: String
        var color: RGBAColor?
    }

    func readout(sample: TelemetrySample?, projectTime: Double) -> Readout {
        let decimals = max(1, min(3, params.decimals))
        switch params.mode {
        case .currentLap:
            return Readout(text: lapTime(sample?.lapTiming.elapsedInLap, decimals: decimals), color: nil)
        case .lastLap:
            return Readout(text: lapTime(sample?.lapTiming.lastLapTime, decimals: decimals), color: nil)
        case .bestLap:
            return Readout(text: lapTime(bestLap(sample: sample)?.time, decimals: decimals), color: nil)
        case .session:
            let seconds = sample.map { $0.time - (context.sampler?.session.timeRange?.lowerBound ?? 0) }
            return Readout(text: lapTime(seconds, decimals: decimals), color: nil)
        case .projectTime:
            return Readout(text: lapTime(projectTime, decimals: decimals), color: nil)
        case .timeOfDay:
            return Readout(text: timeOfDay(sample: sample) ?? "--:--:--", color: nil)
        case .deltaToBest where params.deltaReference == .comparedLap && context.lapComparison != nil:
            guard let delta = context.deltaToComparedLap(at: projectTime) else {
                return Readout(text: "--.--", color: nil)
            }
            let text = TimeParsing.deltaString(delta, decimals: decimals)
            return Readout(text: text, color: color(forDelta: text))
        case .projectedLap where params.deltaReference == .comparedLap && context.lapComparison != nil:
            guard let warp = context.lapComparison, let delta = context.deltaToComparedLap(at: projectTime) else {
                return Readout(text: "--:--.--", color: nil)
            }
            // The other lap's time plus how far behind it this one is.
            let other = context.followsComparedLap ? warp.lapDuration : warp.comparedDuration
            let color = color(forDelta: TimeParsing.deltaString(delta, decimals: decimals))
            return Readout(text: lapTime(other + delta, decimals: decimals), color: color)
        case .deltaToBest where params.deltaReference == .personalBest && context.personalBest != nil:
            guard let delta = deltaToPersonalBest(sample: sample) else { return Readout(text: "--.--", color: nil) }
            let text = TimeParsing.deltaString(delta, decimals: decimals)
            return Readout(text: text, color: color(forDelta: text))
        case .projectedLap where params.deltaReference == .personalBest && context.personalBest != nil:
            guard let pb = context.personalBest, let delta = deltaToPersonalBest(sample: sample) else {
                return Readout(text: "--:--.--", color: nil)
            }
            let color = color(forDelta: TimeParsing.deltaString(delta, decimals: decimals))
            return Readout(text: lapTime(pb.duration + delta, decimals: decimals), color: color)
        case .deltaToBest:
            guard let sample, let session = context.sampler?.session,
                let delta = LapComparison.delta(
                    at: sample.time, session: session, reference: params.deltaReference.comparison)
            else { return Readout(text: "--.--", color: nil) }
            let text = TimeParsing.deltaString(delta, decimals: decimals)
            return Readout(text: text, color: color(forDelta: text))
        case .projectedLap:
            let reference = params.deltaReference.comparison
            guard let sample, let session = context.sampler?.session,
                let projected = LapComparison.projectedLapTime(at: sample.time, session: session, reference: reference),
                let delta = LapComparison.delta(at: sample.time, session: session, reference: reference)
            else { return Readout(text: "--:--.--", color: nil) }
            // Coloured as the delta would be, so a lap on course for a best reads green.
            let color = color(forDelta: TimeParsing.deltaString(delta, decimals: decimals))
            return Readout(text: lapTime(projected, decimals: decimals), color: color)
        }
    }

    /// The best lap the Best mode shows (#792): the session's from the first frame, or the quickest
    /// completed before `sample`, as a live timing screen shows it.
    func bestLap(sample: TelemetrySample?) -> (time: Double, number: Int)? {
        switch params.bestLap {
        case .session:
            guard let session = context.sampler?.session, let lap = LapDeltas.sessionBest(in: session),
                let duration = lap.duration
            else { return nil }
            return (duration, lap.number)
        case .soFar:
            guard let time = sample?.lapTiming.bestLapTime, let number = sample?.lapTiming.bestLapNumber else {
                return nil
            }
            return (time, number)
        }
    }

    /// Seconds behind (+) or ahead (−) of the logbook's personal best at the same distance into
    /// the lap (#351): the two laps are of different sessions, so distance is the best alignment
    /// a live readout can have.
    func deltaToPersonalBest(sample: TelemetrySample?) -> Double? {
        guard let sample, let pb = context.personalBest, let session = context.sampler?.session,
            let lap = sample.lapTiming.currentLap, let elapsed = sample.lapTiming.elapsedInLap,
            let distance = session[.distance],
            let into = LapComparison.distanceIntoLap(at: sample.time, lap: lap, distance: distance),
            into <= pb.lengthMeters
        else { return nil }
        return elapsed - pb.elapsed(atDistance: into)
    }

    /// Ahead or behind by the delta as shown: one that rounds to zero is neither.
    func color(forDelta text: String) -> RGBAColor? {
        text.hasPrefix("−") ? params.aheadColor : (text.hasPrefix("+") ? params.behindColor : nil)
    }

    func lapTime(_ seconds: Double?, decimals: Int) -> String {
        seconds.map { TimeParsing.lapTimeString($0, decimals: decimals) } ?? "--:--.--"
    }

    /// Wall-clock time from the data: absolute when the file carries epoch timestamps, otherwise
    /// relative to the session's recorded start.
    func timeOfDay(sample: TelemetrySample?) -> String? {
        guard let sample, let session = context.sampler?.session else { return nil }
        let epoch: Double
        if let created = session.info.createdAt {
            epoch = created.timeIntervalSince1970 + (sample.time - (session.timeRange?.lowerBound ?? sample.time))
        } else if sample.time > 1_000_000_000 {
            epoch = sample.time
        } else {
            return nil
        }
        return Date(timeIntervalSince1970: epoch).formatted(Self.clockFormat)
    }

    static let clockFormat = Date.FormatStyle(date: .omitted, time: .standard).hour(.twoDigits(amPM: .omitted))

    func labelText(sample: TelemetrySample?) -> String {
        var parts: [String] = []
        if let label = params.label, !label.isEmpty {
            parts.append(label)
        } else {
            switch params.mode {
            // A run of a point-to-point course says so (#552); the driving between has no lap.
            case .currentLap: parts.append(sample?.lapTiming.currentLap?.kind == .run ? "RUN" : "LAP")
            case .lastLap: parts.append("LAST")
            case .bestLap: parts.append("BEST")
            case .session: parts.append("TIME")
            case .projectTime: parts.append("VIDEO")
            case .timeOfDay: parts.append("CLOCK")
            case .deltaToBest: parts.append("DELTA")
            case .projectedLap: parts.append("PROJECTED")
            }
        }
        if params.showLapNumber {
            switch params.mode {
            case .currentLap, .session, .deltaToBest, .projectedLap, .projectTime, .timeOfDay:
                if let lap = sample?.lapTiming.currentLap { parts.append(String(lap.number)) }
            case .bestLap:
                if let lap = bestLap(sample: sample)?.number { parts.append(String(lap)) }
            case .lastLap:
                if let lap = sample?.lapTiming.currentLap { parts.append(String(max(lap.number - 1, 0))) }
            }
        }
        return parts.joined(separator: " ")
    }
}
