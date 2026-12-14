import Foundation
import ProjectModel

// MARK: - What the clocks and the Logbook say of a match (#860)

extension MotionSync {
    /// How far apart, in seconds, the camera's clock and the log's must put the video and the data
    /// before the status line says so (#860). The clocks are only asked once they do not overlap at
    /// all; a camera clock a few minutes out is common enough to pass without a word, and a driver's
    /// sessions at a track day are further apart than this.
    public static let defaultFarApart: Double = 600

    /// What else is known of a data file lined up with a video by its sound or movement (#860), as
    /// the status line weighs it. Sound and movement alone cannot always tell the video's own log
    /// from another session of the same car at the same circuit: two sessions can sound alike, lap
    /// for lap. So the clocks are asked too, and the Logbook.
    public enum Doubt: Sendable, Equatable {
        /// Nothing says the file is not the video's: the clocks agree or are close, or the video's
        /// clock is one someone sets and the Logbook has the video as a clip of the file's own session.
        case none
        /// A clock someone sets (a file's creation time, a camera's own clock) puts the video far
        /// from the log, and nothing else is known: the clock may simply be wrong.
        case cameraClock(gap: Double)
        /// The file was most likely recorded at another time than the video: its GPS clock puts the
        /// video far from the log (`byGPSClock`), or the Logbook has the video as a clip of another
        /// session than the file's. `clipOf` names the Logbook's session for the video, when it
        /// has one that is not the file's. The status line asks; it never calls the match good.
        case askWhose(gap: Double, byGPSClock: Bool, clipOf: String?)
    }

    /// The doubt about a match: `gap` is how far the video's clock puts the video from the log
    /// (`TimestampSync.clockGap`: positive when the video starts after the log ends), `nil` when the
    /// clocks overlap or either has none; `gpsClock` is whether that clock is the video's GPS clock,
    /// which nobody sets; `videoSession` is the Logbook session the video is a clip of, and
    /// `fileSession` the one the data file is, when the Logbook knows them.
    public static func doubt(
        gap: Double?, farApart: Double = defaultFarApart, gpsClock: Bool, videoSession: (id: UUID, title: String)?,
        fileSession: UUID?
    ) -> Doubt {
        guard let gap, abs(gap) >= farApart else { return .none }
        let otherSession = videoSession.flatMap { $0.id == fileSession ? nil : $0.title }
        if gpsClock { return .askWhose(gap: gap, byGPSClock: true, clipOf: otherSession) }
        guard let videoSession, let fileSession else { return .cameraClock(gap: gap) }
        return videoSession.id == fileSession ? .none : .askWhose(gap: gap, byGPSClock: false, clipOf: otherSession)
    }

    /// "2 hours", "1 day, 3 hours": how far apart the clocks are, in words.
    public static func distance(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.day, .hour, .minute, .second]
        formatter.maximumUnitCount = 2
        return formatter.string(from: abs(seconds)) ?? "\(Int(abs(seconds))) seconds"
    }

    /// The name of the undo step that lines the file up, for what happened (#860).
    public static func undoName(for doubt: Doubt) -> String {
        if case .askWhose = doubt { return "Line Up Data from Another Session" }
        return "Auto-Sync by Motion"
    }
}

extension MotionSync.Suggestion {
    /// What the status line says once the data is lined up, weighing what the clocks and the
    /// Logbook say as well as the match (#860).
    public func sentence(_ doubt: MotionSync.Doubt) -> String {
        Self.sentence(source: source, channel: channel, isConvincing: isConvincing, doubt: doubt)
    }

    /// The sentence for each doubt:
    /// - none: "Lined up the video and the data by the video's sound and the car's speed: a good match."
    /// - a clock someone sets: the same, "though the camera's clock puts the video 2 hours after
    ///   the log ends."
    /// - recorded at another time: it asks — "By the video's GPS clock this file was recorded
    ///   2 hours before the video: is it this video's data?", or "This file was recorded 2 hours
    ///   before the video, which the Logbook has as a clip of …: is it this video's data?" — and
    ///   never calls the match good.
    public static func sentence(
        source: String, channel: String, isConvincing: Bool, doubt: MotionSync.Doubt
    ) -> String {
        switch doubt {
        case .none:
            return sentence(source: source, channel: channel, isConvincing: isConvincing)
        case .cameraClock(let gap):
            let by = "Lined up the video and the data by \(words(source: source, channel: channel))"
            let clock = "the camera's clock puts the video \(MotionSync.distance(gap)) \(side(of: gap))"
            return isConvincing
                ? "\(by): a good match, though \(clock)."
                : "\(by), but the match is weak and \(clock): check it with Synchronize with Video…"
        case .askWhose(let gap, let byGPSClock, let session):
            let when = "\(MotionSync.distance(gap)) \(gap > 0 ? "before" : "after") the video"
            let recorded =
                byGPSClock
                ? "By the video's GPS clock this file was recorded \(when)" : "This file was recorded \(when)"
            let clip = session.map { ", which the Logbook has as a clip of \($0)" } ?? ""
            let match = isConvincing ? "" : ", and the match is weak"
            return
                "\(recorded)\(clip): is it this video's data? Lined up by \(words(source: source, channel: channel)) "
                + "for now\(match); Undo takes it back."
        }
    }

    /// "the video's sound and the car's speed": what was matched on each side.
    static func words(source: String, channel: String) -> String {
        let video = source == "audio loudness" ? "the video's sound" : "the movement in the picture"
        let data =
            switch channel {
            case "speed": "the car's speed"
            case "g-force": "the car's g-forces"
            default: "the log's \(channel)"
            }
        return "\(video) and \(data)"
    }

    /// Where the camera's clock puts the video against the log.
    static func side(of gap: Double) -> String { gap > 0 ? "after the log ends" : "before the log starts" }
}

extension ProjectLogbook {
    /// The Logbook session that the video at `url` is a clip of (#860): the clip kept at that path,
    /// as its first file or a chapter, else the clip with that file's fingerprint (a recording
    /// moved since). `nil` when no day has the video or its clip has no session.
    ///
    /// Plain loops over a named array, as `TrackDayImport.knownClip` has them (#653).
    public static func sessionOfClip(at url: URL, logbook: Logbook) -> LogbookEntry? {
        let path = url.standardizedFileURL.path
        let days = logbook.days()
        var sessionID: UUID?
        for day in days {
            if let clip = day.clips.first(where: { $0.path == path || $0.chapterPaths.contains(path) }) {
                sessionID = clip.sessionID
                break
            }
        }
        if sessionID == nil, let fingerprint = try? ClipMatcher.fingerprint(of: url).hex {
            for day in days {
                if let clip = day.clips.first(where: { $0.fingerprint == fingerprint }) {
                    sessionID = clip.sessionID
                    break
                }
            }
        }
        return sessionID.flatMap { logbook.entry(id: $0) }
    }
}
