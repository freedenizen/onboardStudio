import Foundation

public enum TimerMode: String, Codable, Sendable, CaseIterable {
    /// Time since the current lap started.
    case currentLap
    case lastLap
    case bestLap
    /// Time since the data session started.
    case session
    /// Time since the start of the project (the video's own clock).
    case projectTime
    /// Wall-clock time of day at the data's timestamp.
    case timeOfDay
    /// Current lap time ahead (−) or behind (+) the best lap at the same distance into the lap.
    case deltaToBest
    /// What the lap in progress will come to if the rest of it goes as the compared lap did: that
    /// lap's time plus the delta now (#155).
    case projectedLap

    public var displayName: String {
        switch self {
        case .currentLap: "Current lap"
        case .lastLap: "Last lap"
        case .bestLap: "Best lap"
        case .session: "Session time"
        case .projectTime: "Video time"
        case .timeOfDay: "Time of day"
        case .deltaToBest: "Delta to best lap"
        case .projectedLap: "Projected lap"
        }
    }
}

public struct TimerParams: Hashable, Codable, Sendable {
    public var mode: TimerMode
    public var showLapNumber: Bool
    public var label: String?
    public var textColor: RGBAColor
    public var backgroundColor: RGBAColor
    /// Fractional digits shown (1…3).
    public var decimals: Int
    /// Colours for a delta or projected readout: ahead of / behind the best lap.
    public var aheadColor: RGBAColor
    public var behindColor: RGBAColor
    /// The lap a delta or projected readout compares with. Files from before 0.17 used the best lap so far.
    public var deltaReference: LapReference
    /// Which best lap the Best mode shows (#792). New timers show the session's, so a video of the
    /// best lap reads that lap's time from its first frame; a timer saved before then shows the
    /// best lap completed so far, as a live timing screen does, and `Project.migrateIfNeeded()`
    /// pins it there.
    public var bestLap: BestLapScope

    public init(
        mode: TimerMode = .currentLap,
        showLapNumber: Bool = true,
        label: String? = nil,
        textColor: RGBAColor = .white,
        backgroundColor: RGBAColor = .translucentBlack,
        decimals: Int = 2,
        aheadColor: RGBAColor = RGBAColor(red: 0.25, green: 0.85, blue: 0.35),
        behindColor: RGBAColor = .red,
        deltaReference: LapReference = .sessionBest,
        bestLap: BestLapScope = .session
    ) {
        self.mode = mode
        self.showLapNumber = showLapNumber
        self.label = label
        self.textColor = textColor
        self.backgroundColor = backgroundColor
        self.decimals = decimals
        self.aheadColor = aheadColor
        self.behindColor = behindColor
        self.deltaReference = deltaReference
        self.bestLap = bestLap
    }

    private enum CodingKeys: String, CodingKey {
        case mode, showLapNumber, label, textColor, backgroundColor, decimals, aheadColor, behindColor
        case deltaReference, bestLap
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TimerParams()
        mode = try c.decodeIfPresent(TimerMode.self, forKey: .mode) ?? d.mode
        showLapNumber = try c.decodeIfPresent(Bool.self, forKey: .showLapNumber) ?? d.showLapNumber
        label = try c.decodeIfPresent(String.self, forKey: .label)
        textColor = try c.decodeIfPresent(RGBAColor.self, forKey: .textColor) ?? d.textColor
        backgroundColor = try c.decodeIfPresent(RGBAColor.self, forKey: .backgroundColor) ?? d.backgroundColor
        decimals = try c.decodeIfPresent(Int.self, forKey: .decimals) ?? d.decimals
        aheadColor = try c.decodeIfPresent(RGBAColor.self, forKey: .aheadColor) ?? d.aheadColor
        behindColor = try c.decodeIfPresent(RGBAColor.self, forKey: .behindColor) ?? d.behindColor
        deltaReference = try c.decodeIfPresent(LapReference.self, forKey: .deltaReference) ?? .bestLap
        // Absent before #792. The migrations of a project, a template and a style pin `.soFar` on
        // a file saved before then; this decoder cannot tell such a file from a new one.
        bestLap = try c.decodeIfPresent(BestLapScope.self, forKey: .bestLap) ?? d.bestLap
    }
}

/// Which best lap a timer's Best mode shows (#792).
public enum BestLapScope: String, Codable, Sendable, CaseIterable {
    /// The quickest full lap of the whole session, from the first frame on.
    case session
    /// The quickest lap completed before now, as a live timing screen shows it.
    case soFar

    public var displayName: String {
        switch self {
        case .session: "Session best lap"
        case .soFar: "Best lap so far"
        }
    }
}
