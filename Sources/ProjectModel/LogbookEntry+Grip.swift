import Foundation
import TelemetryKit

/// What a session showed of the car's grip (#558), kept on its Logbook entry: the envelope its
/// laps reached, and its best lap's G, so the lap can be read again against the car's limit as the
/// logbook learns it.
public struct GripRecord: Hashable, Codable, Sendable {
    public var envelope: GripEnvelope
    public var bestLap: GripTrace?
    /// The key of the turns `bestLap`'s corners were found at and named by (`TurnsKey`, #907);
    /// `nil` for one read before it was kept.
    public var turns: String?

    public init(envelope: GripEnvelope, bestLap: GripTrace?, turns: String? = nil) {
        self.envelope = envelope
        self.bestLap = bestLap
        self.turns = turns
    }

    /// `session`'s; `nil` without G to read (no laps, no position, a straight-line log). Each lap's
    /// G is read as Coaching reads it (#828): from the GPS when what was recorded does not follow
    /// the car. A turn right counts positive whatever the logger's convention (#830), so the
    /// sessions of one car can be set against each other. A sample that stands well above what the
    /// lap's other source says does not count towards the envelope (#859).
    public init?(session: TelemetrySession, gChannels: GChannelCheck.Options = .init()) {
        let laps = GripEnvelope.lapsReadForGrip(of: session, gChannels: gChannels)
        guard let envelope = GripEnvelope.measure(laps: laps) else { return nil }
        self.envelope = envelope
        // The best lap read as the envelope's laps are, so it is set against the limit the same way round.
        let best = LapDeltas.sessionBest(in: session).flatMap { lap in
            laps.first { $0.profile.pieces.first?.lapNumber == lap.number }?.profile
                ?? LapProfile(lap: lap, in: session).flatMap { profile in
                    GripEnvelope.readForGrip([profile], of: session, gChannels: gChannels).first?.profile
                }
        }
        bestLap = best.flatMap { profile in
            let corners = session.agreedCorners(of: profile)
            return GripTrace(profile, corners: corners, labels: session.cornerNames(for: corners).map(\.label))
        }
        turns = session.turnsKey
    }
}

extension LogbookEntry {
    /// The reading `grip` is from. 1 (#558): the first. 2 (#828): each lap's G read from the GPS
    /// when what was recorded does not follow the car. 3 (#830): a turn right positive whatever
    /// the logger's convention. 4 (#859): a sample standing well above what the lap's other source
    /// says is left out, and a direction needs more samples for a reach of its own.
    public static let gripMeasurement = 4

    /// Whether its grip is still to be read: it was entered before it was, or it was read before
    /// recorded G was checked (#828), before left and right were settled (#830) or before samples
    /// no car makes were left out (#859). One read then that showed no grip is left as it is: almost
    /// always a session with no complete laps or no position, which the check cannot change, and
    /// reading every such file again would cost far more than the rare one it could.
    public var needsGripReading: Bool {
        gripMeasurement < 1 || (gripMeasurement < Self.gripMeasurement && grip != nil)
    }

    /// Whether its Grip row names its corners by turns other than the circuit's now (#907): read
    /// with no circuit's turns, or before they were set or renamed in Name Turns…. `definition` is
    /// the configuration's, as the session is read with it (`LogbookReferences.definition(for:in:)`).
    /// Only a grip whose best lap has corners to name, and one not waiting to be read anyway. A
    /// grip kept before the key was counts as named by no circuit's turns.
    public func gripNamesOtherTurns(than definition: TrackDefinition?) -> Bool {
        guard !needsGripReading, let grip, grip.bestLap?.corners.isEmpty == false else { return false }
        return (grip.turns ?? "") != (definition?.turnsKey ?? "")
    }

    /// Something kept with the entry is from before it was read: sectors, GPS, grip, or the
    /// figures read around unsound GPS (#753).
    public var needsAReading: Bool {
        needsSplitReading || needsGPSReading || needsGripReading || needsFigureReading
    }

    /// Something the Logbook reads again from the file by itself, without the entry being shown:
    /// figures read before #753, grip learned before #828, #830 or #859. Both feed views of many sessions at once
    /// (the Season, the car's grip limit), which would otherwise be wrong until each was opened.
    public var needsReadingAgain: Bool { needsFigureReading || needsGripReading }

    /// `grip` when it was read as the Logbook reads it now; `nil` while it waits to be read again.
    /// What sets sessions against each other — the car's limit, a best lap's share of it — reads
    /// this, so an envelope learned the old way round (#830) is never merged with ones learned the
    /// new way: until it is read again the session counts as one whose grip is not known.
    public var currentGrip: GripRecord? { needsGripReading ? nil : grip }

    /// The positions a second its GPS gave, when that is too few to read grip from (#890): below
    /// the rate `options` rate poor (Settings ▸ GPS). The G of such a session is often worked out
    /// from those positions, and its corners are found on a path drawn through them, so neither its
    /// envelope nor its corner-by-corner use says anything of the car. `nil` when the rate is
    /// enough, or the positions have not been judged.
    public func gripTooFewPositions(_ options: GPSQuality.Options = .init()) -> Double? {
        guard let gps else { return nil }
        let poorRate = gps.rated(with: options).findings.contains { finding in
            guard case .rate = finding.issue else { return false }
            return finding.rating == .poor
        }
        return poorRate ? gps.rateHertz : nil
    }

    /// `currentGrip`, unless its positions are too few to read grip from (#890): what feeds the
    /// car's limit and the Trends chart.
    public func soundGrip(_ options: GPSQuality.Options = .init()) -> GripRecord? {
        gripTooFewPositions(options) == nil ? currentGrip : nil
    }

    public mutating func readGrip(of session: TelemetrySession) {
        grip = GripRecord(session: session)
        gripMeasurement = Self.gripMeasurement
    }
}
