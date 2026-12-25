import Foundation
import TelemetryKit

/// The figures a logbook entry keeps about the car — its top speed, how far it drove, each lap's
/// top and lowest speed — read only from the stretches of its session where the GPS was sound
/// (#753). A camera that lost the sky reported speeds twice the car's and positions that leapt,
/// and they became a top speed and most of a season's distance.
extension LogbookEntry {
    /// The reading the figures are from. 1 (#753): around the stretches without a full fix and the
    /// margin either side of each jump.
    public static let figuresMeasurement = 1

    /// Whether its figures are to be read from its file again: they were read before #753, and
    /// they are ones the reading can change — a camera's recording, a session whose positions
    /// jumped, or one whose GPS was never judged. Any other session's figures come out the same,
    /// and reading it again would cost the time and move nothing.
    public var needsFigureReading: Bool {
        guard figuresMeasurement < Self.figuresMeasurement else { return false }
        if isCameraRecording || needsGPSReading { return true }
        return !(gps?.jumps.isEmpty ?? true)
    }

    /// Puts the top speed, the distance and the laps' speeds and sectors of `session` on the entry,
    /// read without the stretches its GPS cannot be trusted in, and what its GPS said with them, so
    /// the Logbook can say what was left out. The laps themselves and everything the driver wrote
    /// are left alone.
    public mutating func readFigures(of session: TelemetrySession) {
        readWholeSessionFigures(of: session)
        readSplits(of: session)
        figuresMeasurement = Self.figuresMeasurement
    }

    /// Of those, the ones that belong to no lap.
    public mutating func readWholeSessionFigures(of session: TelemetrySession) {
        topSpeed = SessionStats.topSpeed(of: session, leavingOut: session.unsoundStretches)
        distanceMeters = Self.distance(of: session)
        readGPS(of: session)
    }
}
