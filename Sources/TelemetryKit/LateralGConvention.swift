import Foundation

/// Which way a turn counts in a lap's lateral G (#830). `ChannelRole.lateralG` and G from the GPS
/// count a right turn positive; loggers on ISO 8855 axes, which RaceChrono follows, a left one, and
/// the importers keep what the file says. Grip compares sessions from any logger, so it reads every
/// lap right positive, measuring each lap's way against the bend of its GPS path rather than
/// assuming it from the format.
public enum LateralGConvention: Sendable, Hashable {
    case rightPositive
    case leftPositive

    /// The way most of `readings` that say one count; `nil` when none says, or as many say one way
    /// as the other.
    static func vote(_ readings: [LateralGConvention?]) -> LateralGConvention? {
        let said = readings.compactMap { $0 }
        let left = said.filter { $0 == .leftPositive }.count
        guard !said.isEmpty, left * 2 != said.count else { return nil }
        return left * 2 > said.count ? .leftPositive : .rightPositive
    }
}

extension LapProfile {
    /// Which way this lap's lateral G counts a turn, measured against the bend of its GPS path:
    /// `.rightPositive` for lateral G read from the GPS; `nil` when the lap cannot say — no lateral
    /// G, no heading to set it against, too little turning, or a trace that follows the path
    /// neither way (`GChannelCheck.Options.minimumLateralCorrelation`).
    public func lateralGConvention(options: GChannelCheck.Options = .init()) -> LateralGConvention? {
        lateralGConvention(check: GChannelCheck(self, options: options), options: options)
    }

    /// The same with the lap's check already made.
    func lateralGConvention(check: GChannelCheck?, options: GChannelCheck.Options) -> LateralGConvention? {
        guard channels[.lateralG] != nil else { return nil }
        guard source(of: .lateralG) == .recorded else { return .rightPositive }
        guard let correlation = check?.lateral, abs(correlation) >= options.minimumLateralCorrelation else {
            return nil
        }
        return correlation < 0 ? .leftPositive : .rightPositive
    }

    /// Which way this lap's lateral G counts a turn, by its own measure, else, when it records
    /// lateral G, by most of `session`'s laps that can say; `nil` when neither can.
    public func lateralGConvention(in session: TelemetrySession?, options: GChannelCheck.Options = .init())
        -> LateralGConvention?
    {
        if let own = lateralGConvention(options: options) { return own }
        guard source(of: .lateralG) == .recorded, let session else { return nil }
        return GripEnvelope.lateralGConvention(in: session, options: options)
    }

    /// This lap with its lateral G counting a right turn positive, as grip reads it, given the way
    /// it counts now; itself when that is right positive or not known.
    public func countingRightTurnsPositive(from convention: LateralGConvention?) -> LapProfile {
        convention == .leftPositive ? mirroringLateralG() : self
    }
}

extension GripEnvelope {
    /// Which way `session`'s recorded lateral G counts a turn, by most of its laps that can say;
    /// `nil` when it records none or none of its laps can say. A lap too damaged to check
    /// (`isAffordableToCheck`) says nothing, as it is not checked for Grip Used either.
    public static func lateralGConvention(in session: TelemetrySession, options: GChannelCheck.Options = .init())
        -> LateralGConvention?
    {
        let profiles = session.laps.filter { isAffordableToCheck($0, in: session) }.compactMap {
            LapProfile(lap: $0, in: session)
        }
        return LateralGConvention.vote(
            profiles.filter { $0.source(of: .lateralG) == .recorded }.map { $0.lateralGConvention(options: options) })
    }

    /// The same reach with left and right the other way round: the envelope as a lap whose lateral
    /// G counts a left turn positive draws it.
    public var mirrored: GripEnvelope {
        GripEnvelope(reach: (0..<Self.directions).map { reach[(Self.directions - $0) % Self.directions] })
    }

    /// The envelope as a lap whose lateral G counts a turn `convention`'s way draws it.
    public func drawn(_ convention: LateralGConvention) -> GripEnvelope {
        convention == .leftPositive ? mirrored : self
    }
}
