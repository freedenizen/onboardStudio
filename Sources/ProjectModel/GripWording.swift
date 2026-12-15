import Foundation
import TelemetryKit

/// Grip use in words (#558), as the Logbook, Coaching and Trends say it.
public enum GripWording {
    /// "Used 82% of the grip braking and turning · 14% of the lap near the limit · 3.2 s coasting".
    public static func measurements(_ use: GripUse) -> String {
        [
            "Used \(percent(use.meanUsed)) of the grip braking and turning",
            "\(percent(use.nearLimit)) of the lap near the limit",
            use.coastingSeconds >= 0.5 ? String(format: "%.1f s coasting", use.coastingSeconds) : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    /// "Braking stopped before turning into Turns 2 and 5." — the corners whose combined G fell
    /// below `Options.gapBelow` of the limit between braking and turning; `nil` when none did.
    public static func gaps(_ use: GripUse, options: GripUse.Options = .init()) -> String? {
        let labels = use.corners.filter { ($0.gap?.lowestUsed ?? 1) < options.gapBelow }.map(\.label)
        guard !labels.isEmpty else { return nil }
        let turns = labels.count == 1 ? "Turn \(labels[0])" : "Turns \(labels.formattedList)"
        return "Braking stopped before turning into \(turns)."
    }

    /// "This session reached 0.50 G at most, far below the 1.40 G the car's other sessions show: too
    /// far apart to say how much of the grip it used." — the line given instead of `measurements`
    /// when the car's best is far beyond what the session itself reached (#859); `nil` otherwise.
    public static func farBeyond(_ own: GripEnvelope, limit: CarGripLimit, factor: Double = CarGrip.farBeyondFactor)
        -> String?
    {
        guard limit.isFarBeyond(own, factor: factor) else { return nil }
        return String(
            format: "This session reached %.2f G at most, far below the %.2f G the car's other sessions show: "
                + "too far apart to say how much of the grip it used.", own.peak, limit.best.peak)
    }

    /// "No figure: only 4 positions a second, and grip is read from 5 or more. …" — the line the
    /// Grip row gives instead of a share for a session whose GPS is rated poor for its rate (#890).
    public static func tooFewPositions(_ hertz: Double, poorBelow: Double) -> String {
        "No figure: only \(GPSQuality.rate(hertz)) a second, and grip is read from "
            + "\(GPSQuality.number(poorBelow)) or more. The corners, and often the G, are worked out from "
            + "those positions."
    }

    /// "Against 1.00–1.20 G from 3 sessions, dry".
    public static func against(_ limit: CarGripLimit) -> String { "Against \(limit.summary)" }

    public static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }
}

extension LogbookEntry {
    /// Why the session's grip is not given (#890): its positions came too seldom by `options` to
    /// read grip from. `nil` when they did not, or its grip was never read.
    public func gripNotRead(_ options: GPSQuality.Options = .init()) -> String? {
        guard currentGrip != nil, let hertz = gripTooFewPositions(options) else { return nil }
        return GripWording.tooFewPositions(hertz, poorBelow: options.poorRateHertz)
    }

    /// The best lap's grip use against `limit`, when the session's G was read as it is read now.
    public func gripUse(against limit: CarGripLimit) -> GripUse? {
        currentGrip?.bestLap.flatMap { GripUse.measure($0, envelope: limit.limit) }
    }

    /// Why the session's grip use against `limit` is not given (#859): the car's best is far beyond
    /// what the session itself reached. `nil` when it can be read, or the grip is not known.
    public func gripFarBelow(_ limit: CarGripLimit, factor: Double = CarGrip.farBeyondFactor) -> String? {
        currentGrip.flatMap { GripWording.farBeyond($0.envelope, limit: limit, factor: factor) }
    }
}
