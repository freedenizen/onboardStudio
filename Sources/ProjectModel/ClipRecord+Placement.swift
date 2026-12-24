import Foundation
import TelemetryKit

/// How a clip came to be where it is against its session (#928), for the import report and the
/// Logbook to say. It answers from the same rules `start(inSession:)` places the clip by.
extension ClipRecord {
    public enum Placement: Hashable, Sendable {
        /// By the camera's clock, with where that clock came from (`ClipRecord.clock`).
        case byClock(String?)
        /// From the sound and movement of the clip, matched against the log.
        case bySoundAndMovement
        /// The driver lined it up.
        case byHand
        /// Nothing puts it on the session's clock yet.
        case notLinedUp
        /// The session was read from this recording's own GPS: there is nothing to line up.
        case ownSession

        /// What `ClipMatcher.record` calls a file's own date, the last word when the camera wrote
        /// no clock of its own.
        public static let fileDate = "file date"

        /// How the clip was lined up, to follow "GX010001.MP4: …" or stand after a semicolon.
        public var phrase: String {
            switch self {
            case .byClock(Self.fileDate): "lined up by the file's date, as the camera kept no clock"
            case .byClock(let clock?): "lined up by the camera's clock (\(clock))"
            case .byClock(nil): "lined up by the camera's clock"
            case .bySoundAndMovement: "lined up by the clip's sound and movement"
            case .byHand: "lined up by hand"
            case .notLinedUp: "not lined up with it yet"
            case .ownSession: "its own GPS is the session's data, so there is nothing to line up"
            }
        }
    }

    /// How the clip is placed against `sessionID`; the arguments are those of
    /// `start(inSession:timeRange:sessionTime:)`. `.notLinedUp` exactly when that is `nil`.
    public func placement(
        inSession sessionID: UUID, timeRange: ClosedRange<Double>?, sessionTime: (Double) -> Double?
    ) -> Placement {
        placed(inSession: sessionID, timeRange: timeRange, sessionTime: sessionTime)?.by ?? .notLinedUp
    }

    /// How the clip is placed against a session of the logbook, as read when the caller has it.
    /// Without it the session's date and length stand for its clock, as they do when a clip is
    /// matched to its session, so a report need not read the log again.
    public func placement(in entry: LogbookEntry, _ session: TelemetrySession? = nil) -> Placement {
        if isRecording(of: entry) { return .ownSession }
        if let session {
            return placement(
                inSession: entry.id, timeRange: session.timeRange, sessionTime: session.sessionTime(forEpoch:))
        }
        let began = entry.date?.timeIntervalSince1970
        return placement(
            inSession: entry.id, timeRange: 0...max(entry.durationSeconds ?? 0, 0),
            sessionTime: { epoch in began.map { epoch - $0 } })
    }

    /// Whether `entry` was read from this recording's own GPS (#394): the clip and the session are
    /// one file, known by its path, or by its name and length once one of them has been moved.
    public func isRecording(of entry: LogbookEntry) -> Bool {
        guard hasGPS, entry.isCameraRecording else { return false }
        if entry.file.path == path { return true }
        return byteCount > 0 && entry.file.byteCount == byteCount
            && URL(fileURLWithPath: entry.file.path).lastPathComponent == name
    }

    // MARK: - Lining up by hand

    /// Gives the clip to a session by hand, or to none. Where it was lined up with the session it
    /// leaves means nothing to the next (#751); given to the one it has, it stays where it is.
    public mutating func assign(toSession id: UUID?) {
        if id != sessionID { lineUp = nil }
        sessionID = id
        matchedBy = id == nil ? nil : .byHand
    }

    /// Says where the recording's first frame is on its session's clock, in the session's own
    /// seconds: before the camera's clock from now on. `false`, and nothing changed, for a clip with
    /// no session or a time that is not a number.
    @discardableResult
    public mutating func lineUpByHand(at sessionTime: Double) -> Bool {
        guard let sessionID, sessionTime.isFinite else { return false }
        lineUp = LineUp(sessionID: sessionID, sessionTime: sessionTime, origin: .byHand)
        return true
    }

    /// Takes the driver's line-up away: the clip is placed by its clock again, or by its picture.
    @discardableResult
    public mutating func clearLineUpByHand() -> Bool {
        guard lineUp?.origin == .byHand else { return false }
        lineUp = nil
        return true
    }
}

extension Logbook {
    /// Changes the clip `id` on whichever day has it and saves that day; `change` answers whether
    /// it changed anything. `false`, and nothing written, when it did not or no day has the clip.
    @discardableResult
    public func updateClip(_ id: UUID, _ change: (inout ClipRecord) -> Bool) throws -> Bool {
        let days = days()
        for var day in days {
            guard let index = day.clips.firstIndex(where: { $0.id == id }) else { continue }
            guard change(&day.clips[index]) else { return false }
            try saveDay(day)
            return true
        }
        return false
    }

    /// Lines the clip up with its session by hand (#928): `sessionTime` is the session's own second
    /// at the recording's first frame. A recording that is its session's own data is left alone.
    @discardableResult
    public func setLineUp(ofClip id: UUID, to sessionTime: Double) throws -> Bool {
        try updateClip(id) { clip in
            if let entry = clip.sessionID.flatMap({ self.entry(id: $0) }), clip.isRecording(of: entry) { return false }
            return clip.lineUpByHand(at: sessionTime)
        }
    }

    /// Moves the clip `seconds` later on its session's clock, or earlier when negative, from
    /// wherever it is now — by the clock, its picture or the driver — and keeps that as set by hand.
    /// `session` is its session as read. `false` when nothing places the clip yet.
    @discardableResult
    public func nudgeLineUp(ofClip id: UUID, by seconds: Double, in session: TelemetrySession) throws -> Bool {
        // A plain loop, as `TrackDayImport.knownClip` has it (#653).
        let days = days()
        for day in days {
            guard let clip = day.clips.first(where: { $0.id == id }) else { continue }
            guard let sessionID = clip.sessionID, let start = clip.start(inSession: sessionID, session) else {
                return false
            }
            return try setLineUp(ofClip: id, to: start + seconds)
        }
        return false
    }

    /// Takes a line-up set by hand away, so the clip is placed as it was before it.
    @discardableResult
    public func clearLineUp(ofClip id: UUID) throws -> Bool {
        try updateClip(id) { $0.clearLineUpByHand() }
    }

    /// Keeps a line-up worked out from the clip's picture or sound (#751), unless the clip has gone to another
    /// session since, or the driver has lined it up themselves.
    @discardableResult
    public func keepLineUp(_ lineUp: ClipRecord.LineUp, ofClip id: UUID) throws -> Bool {
        try updateClip(id) { clip in
            guard clip.sessionID == lineUp.sessionID, clip.isMatchedWithoutClock, clip.lineUp?.origin != .byHand
            else { return false }
            clip.lineUp = lineUp
            return true
        }
    }
}
