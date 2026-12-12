import Foundation
import TelemetryKit

/// What a session showed of the car's grip (#558), kept on its Logbook entry: the envelope its
/// laps reached, and its best lap's G, so the lap can be read again against the car's limit as the
/// logbook learns it.
public struct GripRecord: Hashable, Codable, Sendable {
    public var envelope: GripEnvelope
    public var bestLap: GripTrace?

    public init(envelope: GripEnvelope, bestLap: GripTrace?) {
        self.envelope = envelope
        self.bestLap = bestLap
    }

    /// `session`'s; `nil` without G to read (no laps, no position, a straight-line log). Each lap's
    /// G is read as Coaching reads it (#828): from the GPS when what was recorded does not follow
    /// the car.
    public init?(session: TelemetrySession, gChannels: GChannelCheck.Options = .init()) {
        let laps = GripEnvelope.lapsReadForGrip(of: session, gChannels: gChannels)
        guard let envelope = GripEnvelope.measure(laps: laps) else { return nil }
        self.envelope = envelope
        // The best lap read as the envelope's laps are, so it is set against the limit the same way round.
        let best = LapDeltas.sessionBest(in: session).flatMap { lap in
            laps.first { $0.pieces.first?.lapNumber == lap.number }
                ?? LapProfile(lap: lap, in: session)?.checkingG(in: session, options: gChannels).profile
        }
        bestLap = best.flatMap { profile in
            let corners = session.agreedCorners(of: profile)
            return GripTrace(profile, corners: corners, labels: session.cornerNames(for: corners).map(\.label))
        }
    }
}

extension LogbookEntry {
    /// The reading `grip` is from. 1 (#558): the first. 2 (#828): each lap's G read from the GPS
    /// when what was recorded does not follow the car.
    public static let gripMeasurement = 2

    /// Whether its grip is still to be read: it was entered before it was, or it was read before
    /// recorded G was checked (#828). One read then that showed no grip is left as it is: almost
    /// always a session with no complete laps or no position, which the check cannot change, and
    /// reading every such file again would cost far more than the rare one it could.
    public var needsGripReading: Bool {
        gripMeasurement < 1 || (gripMeasurement < Self.gripMeasurement && grip != nil)
    }

    /// Something kept with the entry is from before it was read: sectors, GPS, grip, or the
    /// figures read around unsound GPS (#753).
    public var needsAReading: Bool {
        needsSplitReading || needsGPSReading || needsGripReading || needsFigureReading
    }

    /// Something the Logbook reads again from the file by itself, without the entry being shown:
    /// figures read before #753, grip learned before #828. Both feed views of many sessions at once
    /// (the Season, the car's grip limit), which would otherwise be wrong until each was opened.
    public var needsReadingAgain: Bool { needsFigureReading || needsGripReading }

    public mutating func readGrip(of session: TelemetrySession) {
        grip = GripRecord(session: session)
        gripMeasurement = Self.gripMeasurement
    }
}
