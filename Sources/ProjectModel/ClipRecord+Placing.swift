import Foundation
import TelemetryKit

/// Where a day's clip starts on the clock of the session it belongs to (#751): the one answer
/// Coaching's Watch, the Analysis picture and Find Traffic in Video all play a clip by.
extension ClipRecord {
    /// A clip lined up with its session other than by the clocks: the session it was lined up with,
    /// the session's own seconds (its log's time axis) at the recording's first frame, and how that
    /// was reached. A recording of several chapters is one clip and has one of these.
    public struct LineUp: Hashable, Sendable {
        public var sessionID: UUID
        public var sessionTime: Double
        public var origin: Origin

        public init(sessionID: UUID, sessionTime: Double, origin: Origin = .soundAndMovement) {
            self.sessionID = sessionID
            self.sessionTime = sessionTime
            self.origin = origin
        }
    }

    /// The session's own seconds at the recording's first frame, for the session `sessionID`
    /// whose time axis runs over `timeRange` and which reads a clock time (seconds since 1970) as
    /// its own with `sessionTime`:
    ///
    /// - where the driver lined it up with that session, when they did (#928);
    /// - else by the camera's clock, when that puts the recording inside the session's time — every
    ///   clip matched by the clocks, and a clip given by hand whose clock was right;
    /// - else, for a clip matched to the session other than by the clocks — given by hand (#751),
    ///   or added to a day its clock did not say (#757) — where its video was lined up with it;
    /// - else `nil`: nothing places it.
    public func start(
        inSession sessionID: UUID, timeRange: ClosedRange<Double>?, sessionTime: (Double) -> Double?
    ) -> Double? {
        placed(inSession: sessionID, timeRange: timeRange, sessionTime: sessionTime)?.start
    }

    /// `start(inSession:timeRange:sessionTime:)`, with which of its rules gave the answer: the one
    /// place the order is written down, so what is said of a clip is what it is played by.
    func placed(
        inSession sessionID: UUID, timeRange: ClosedRange<Double>?, sessionTime: (Double) -> Double?
    ) -> (start: Double, by: Placement)? {
        let kept = lineUp.flatMap { $0.sessionID == sessionID ? $0 : nil }
        if let kept, kept.origin == .byHand { return (kept.sessionTime, .byHand) }
        if let start = clockStart(timeRange: timeRange, sessionTime: sessionTime) { return (start, .byClock(clock)) }
        if isMatchedWithoutClock, let kept { return (kept.sessionTime, .bySoundAndMovement) }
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

extension ClipRecord.LineUp: Codable {
    /// How a line-up was reached.
    public enum Origin: String, Codable, Sendable {
        /// Worked out from the sound and movement of the video (#751).
        case soundAndMovement
        /// Set by the driver (#928): it beats the camera's clock.
        case byHand
    }

    private enum CodingKeys: String, CodingKey { case sessionID, sessionTime, origin }

    /// A day saved before #928 has no origin: every line-up in it was worked out from the video.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            sessionID: try c.decode(UUID.self, forKey: .sessionID),
            sessionTime: try c.decode(Double.self, forKey: .sessionTime),
            origin: (try? c.decodeIfPresent(Origin.self, forKey: .origin)) ?? .soundAndMovement)
    }

    /// Written only when set by hand, so a day with no such line-up is written as it always was.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(sessionID, forKey: .sessionID)
        try c.encode(sessionTime, forKey: .sessionTime)
        if origin != .soundAndMovement { try c.encode(origin, forKey: .origin) }
    }
}
