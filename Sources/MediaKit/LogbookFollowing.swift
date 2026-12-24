import Foundation
import ProjectModel
import TelemetryKit

/// What the Logbook says of the clips of one session that a video follows (#930): where the session is at
/// each clip's first frame, in the seconds the video's own data file counts, or why there is nothing to
/// follow. A clip with nothing to follow keeps the sync the video has.
public struct LogbookFollowing: Sendable, Equatable {
    public enum Standing: Sendable, Equatable {
        /// Lined up: the session's second at the first frame, and how the Logbook came by it.
        case linedUp(at: Double, by: ClipRecord.Placement)
        /// The Logbook has the clip with this session and nothing lines it up yet.
        case notLinedUp
        /// The Logbook has the clip with another session now, or with none.
        case withAnotherSession
        /// The Logbook has no such clip: it was removed, or this is another Mac's.
        case notInLogbook
        /// The Logbook's line-up is in the seconds of another export of the drive, which cannot be told from
        /// the seconds of the file here.
        case countsOtherSeconds
    }

    /// By Logbook clip.
    public let standings: [UUID: Standing]

    /// The session's second at each lined-up clip's first frame: what `Project.follow` takes.
    public var lineUps: [UUID: Double] {
        standings.compactMapValues { if case .linedUp(let start, _) = $0 { start } else { nil } }
    }

    public init(standings: [UUID: Standing]) { self.standings = standings }

    /// Whether a clip whose first frame is at `start` of the session, `length` seconds long, runs at all
    /// while the session does. One that does not has no line-up with it: its data is where it was added.
    public static func runs(from start: Double, for length: Double, during range: ClosedRange<Double>) -> Bool {
        start < range.upperBound && start + length > range.lowerBound
    }

    /// - Parameters:
    ///   - links: the Logbook clips the video follows.
    ///   - records: the Logbook's clips, those that `links` name among them.
    ///   - entry: the session.
    ///   - session: its file as the Logbook reads it.
    ///   - projectData: the session's data as the video has it, when that is another file than `entry`'s;
    ///     `nil` when it is the same one, or the video has no data of the session.
    public init(
        links: [UUID], records: [ClipRecord], entry: LogbookEntry, session: TelemetrySession,
        projectData: TelemetrySession? = nil
    ) {
        var standings: [UUID: Standing] = [:]
        for id in links {
            guard let clip = records.first(where: { $0.id == id }) else {
                standings[id] = .notInLogbook
                continue
            }
            guard clip.sessionID == entry.id else {
                standings[id] = .withAnotherSession
                continue
            }
            let placement = clip.placement(in: entry, session)
            // The session's data counts from its own recording's first frame.
            guard let start = placement == .ownSession ? 0 : clip.start(inSession: entry.id, session) else {
                standings[id] = .notLinedUp
                continue
            }
            let here = projectData.map { Self.second(start, of: session, in: $0) } ?? start
            standings[id] = here.map { .linedUp(at: $0, by: placement) } ?? .countsOtherSeconds
        }
        self.standings = standings
    }

    /// Second `time` of one export of a drive in the seconds another counts (#465). The same second when
    /// both files keep clock time — a date in a file's header may be to the minute, and is not trusted — or
    /// run over the same seconds; else by the laps both have timed alike, whose starts are measured. `nil`
    /// when none of that tells.
    public static func second(_ time: Double, of one: TelemetrySession, in other: TelemetrySession) -> Double? {
        if one.timesAreEpoch, other.timesAreEpoch { return time }
        if let range = one.timeRange, let otherRange = other.timeRange,
            abs(range.lowerBound - otherRange.lowerBound) < 0.001, abs(range.upperBound - otherRange.upperBound) < 0.001
        {
            return time
        }
        let theirs = Dictionary(
            other.laps.filter(\.isComplete).map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        let apart = one.laps.filter(\.isComplete).compactMap { lap -> Double? in
            guard let their = theirs[lap.number], let seconds = lap.duration, let theirSeconds = their.duration,
                abs(seconds - theirSeconds) <= LogbookEntry.SameSession.lapTolerance
            else { return nil }
            return their.start - lap.start
        }.sorted()
        if let middle = apart.dropFirst(apart.count / 2).first,
            let least = apart.first, let most = apart.last, most - least <= 2 * LogbookEntry.SameSession.lapTolerance
        {
            return time + middle
        }
        return nil
    }
}

// MARK: - A clip added by hand

extension ProjectLogbook {
    /// The Logbook's clip whose recording is the file at `url`: by its path, as its first file or a chapter,
    /// else by the file's fingerprint, for one moved since. A file that cannot be read is known by its path.
    public static func clip(at url: URL, in days: [TrackDay]) -> ClipRecord? {
        let path = url.standardizedFileURL.path
        for day in days {
            if let clip = day.clips.first(where: { $0.path == path || $0.chapterPaths.contains(path) }) { return clip }
        }
        guard let fingerprint = try? ClipMatcher.fingerprint(of: url).hex else { return nil }
        for day in days {
            if let clip = day.clips.first(where: { $0.fingerprint == fingerprint }) { return clip }
        }
        return nil
    }

    /// The record of a clip added to a video beside `entry`'s data, given to that session when the clocks or
    /// a convincing match of its sound and movement put it there; `nil` when neither does. A file's own date
    /// is not a clock here: it is when the file was written, and an intro made this evening has one too.
    ///
    /// `known` is a match of the clip the caller has made already, which is not made again.
    public static func placing(
        _ first: URL, chapters: [URL], inSession entry: LogbookEntry, _ session: TelemetrySession,
        known: ClipPlacing.Outcome? = nil, suggest: ClipPlacing.Suggest = ClipPlacing.motionSync
    ) async throws -> ClipRecord? {
        let read = try await ClipMatcher.record(first, chapters: chapters)
        let hasClock = read.clock != ClipRecord.Placement.fileDate
        var clip = ClipRecord(
            path: read.path, bookmark: read.bookmark, byteCount: read.byteCount, fingerprint: read.fingerprint,
            chapterPaths: read.chapterPaths, durationSeconds: read.durationSeconds,
            recordedAt: hasClock ? read.recordedAt : nil, clock: hasClock ? read.clock : nil, hasGPS: read.hasGPS,
            sessionID: entry.id, matchedBy: .clock)
        if clip.isRecording(of: entry) || clip.start(inSession: entry.id, session) != nil { return clip }
        let outcome: ClipPlacing.Outcome
        if let known { outcome = known } else { outcome = try await ClipPlacing.match(clip, session, suggest: suggest) }
        guard case .placed(let place) = outcome, place.isConvincing,
            let lineUp = place.lineUpToKeep(withSession: entry.id)
        else { return nil }
        clip.matchedBy = .byHand
        clip.lineUp = lineUp
        return clip
    }

    /// Enters a clip that `placing` gave to a session on that session's day, and answers the clip as the
    /// Logbook has it. One the Logbook has already is taken as it is there when it belongs to the session,
    /// and given to it when it belongs to none. `nil`, and nothing written, when it is another session's: what
    /// the driver or the clocks said there stands.
    public static func enter(clip: ClipRecord, into logbook: Logbook) throws -> ClipRecord? {
        guard let sessionID = clip.sessionID, let entry = logbook.entry(id: sessionID) else { return nil }
        let days = logbook.days()
        if let kept = self.clip(at: URL(fileURLWithPath: clip.path), in: days) {
            guard kept.sessionID == nil else { return kept.sessionID == sessionID ? kept : nil }
            var given = kept
            try logbook.updateClip(kept.id) {
                $0.assign(toSession: sessionID)
                $0.matchedBy = clip.matchedBy
                $0.lineUp = clip.lineUp
                given = $0
                return true
            }
            return given
        }
        guard var day = entry.trackDayID.flatMap({ logbook.day(id: $0) }) else { return nil }
        day.clips.append(clip)
        try logbook.saveDay(day)
        return clip
    }
}
