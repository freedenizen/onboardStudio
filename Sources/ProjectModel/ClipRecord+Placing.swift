import Foundation
import TelemetryKit

/// Where a day's clip starts on the clock of the session it belongs to (#751): the one answer
/// Coaching's Watch, the Analysis picture and Find Traffic in Video all play a clip by.
extension ClipRecord {
    /// A clip lined up with its session by the sound and movement of its video: the session it was
    /// lined up with, and the session's own seconds (its log's time axis) at the recording's first
    /// frame.
    public struct LineUp: Hashable, Codable, Sendable {
        public var sessionID: UUID
        public var sessionTime: Double

        public init(sessionID: UUID, sessionTime: Double) {
            self.sessionID = sessionID
            self.sessionTime = sessionTime
        }
    }

    /// The session's own seconds at the recording's first frame, for the session `sessionID`
    /// whose time axis runs over `timeRange` and which reads a clock time (seconds since 1970) as
    /// its own with `sessionTime`:
    ///
    /// - by the camera's clock, when that puts the recording inside the session's time — every
    ///   clip matched by the clocks, and a clip given by hand whose clock was right;
    /// - else, for a clip matched to the session other than by the clocks — given by hand (#751),
    ///   or added to a day its clock did not say (#757) — where its video was lined up with it;
    /// - else `nil`: nothing places it.
    public func start(
        inSession sessionID: UUID, timeRange: ClosedRange<Double>?, sessionTime: (Double) -> Double?
    ) -> Double? {
        if let clock = clockStart(timeRange: timeRange, sessionTime: sessionTime) { return clock }
        if isMatchedWithoutClock, let lineUp, lineUp.sessionID == sessionID { return lineUp.sessionTime }
        return nil
    }

    /// The same, for a session as read.
    public func start(inSession sessionID: UUID, _ session: TelemetrySession) -> Double? {
        start(inSession: sessionID, timeRange: session.timeRange, sessionTime: session.sessionTime(forEpoch:))
    }

    /// Whether the clip was matched to `sessionID` other than by the clocks and nothing places it
    /// on that session's clock yet: its video has to be lined up with the session first.
    public func needsLineUp(
        inSession sessionID: UUID, timeRange: ClosedRange<Double>?, sessionTime: (Double) -> Double?
    ) -> Bool {
        isMatchedWithoutClock && self.sessionID == sessionID
            && start(inSession: sessionID, timeRange: timeRange, sessionTime: sessionTime) == nil
    }

    public func needsLineUp(inSession sessionID: UUID, _ session: TelemetrySession) -> Bool {
        needsLineUp(inSession: sessionID, timeRange: session.timeRange, sessionTime: session.sessionTime(forEpoch:))
    }

    /// The recording's start in the session's seconds by the camera's clock, when the recording
    /// and the session overlap at all.
    private func clockStart(timeRange: ClosedRange<Double>?, sessionTime: (Double) -> Double?) -> Double? {
        guard let recordedAt, let timeRange, let start = sessionTime(recordedAt.timeIntervalSince1970) else {
            return nil
        }
        let end = start + max(durationSeconds ?? 0, 0)
        return end >= timeRange.lowerBound && start <= timeRange.upperBound ? start : nil
    }
}
