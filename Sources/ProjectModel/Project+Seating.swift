import Foundation

// A session in a project is its clips, its data and what rides with them. They are in step when every
// clip and the data say the same session second at every project time, that is when
//
//     line-up + start position − offset × speed
//
// is one number for all of them. The line-up is the Logbook's; the rest of that is each clip's own sync.
// So one clip's place on the timeline decides every other sync of its session, and *seating* works them
// out: after a clip is moved, trimmed or given another speed, and after the Logbook's line-up changes
// (#930). It is worked out afresh each time rather than shifted along, so nothing drifts.

extension SyncSettings {
    /// Seconds within which two places are the same: far under a frame, and far over what is lost in
    /// arithmetic on clock times counted from 1970. A sync this close to its place is left untouched, so
    /// going through the conversion never changes a project.
    static let seatTolerance = 1e-4

    /// The input's own second at project time 0.
    var inputTimeAtProjectStart: Double { startPositionInInput - offsetInProject * playSpeed }

    /// Whether the input shows the same moments at the same project times under `other`.
    func isInStep(with other: SyncSettings) -> Bool {
        playSpeed == other.playSpeed
            && abs(inputTimeAtProjectStart - other.inputTimeAtProjectStart) <= Self.seatTolerance
    }
}

extension Input {
    /// A clip's sync as its picture plays (`CompositionBuilder`): a head trim past the start position is
    /// where it starts.
    var playedSync: SyncSettings {
        guard case .video(let settings) = kind, let head = settings.trim.start else { return sync }
        var played = sync
        played.startPositionInInput = max(head, sync.startPositionInInput)
        return played
    }

    /// Project seconds the clip plays, from its length in its own seconds.
    func playedSeconds(ofLength length: Double) -> Double {
        guard case .video(let settings) = kind else { return 0 }
        return (min(settings.trim.end ?? length, length) - playedSync.startPositionInInput) / sync.playSpeed
    }
}

/// How far a clip's line-up with its session moved: later on the session's clock when positive.
public struct LineUpChange: Hashable, Sendable {
    public let input: InputID
    public let seconds: Double
}

extension Project {
    /// The line-up of each clip that follows the session as the file has it, by Logbook clip: the
    /// session's second at its first frame. A clip at another speed than the data is in step with it
    /// nowhere and is left out. With no data of the session in the project they are true only against
    /// each other, which is all that seating needs.
    public func lineUps(ofSession sessionID: UUID) -> [UUID: Double] {
        let clips = clips(following: sessionID)
        guard let first = clips.first else { return [:] }
        let data = data(following: sessionID).first?.sync ?? SyncSettings(playSpeed: first.sync.playSpeed)
        var found: [UUID: Double] = [:]
        for clip in clips {
            guard let link = clip.logbookClip, found[link.clipID] == nil else { continue }
            found[link.clipID] = clip.playedSync.sessionTimeAtFirstFrame(data: data)
        }
        return found
    }

    /// Puts the clip `anchorID` at `sync` — where it is, when `nil` — and everything else of its session
    /// in step with it: its other clips move on the timeline, its data takes the place the line-up gives,
    /// a second logger keeps its place beside that data, and a camera's own telemetry stays with its clip.
    /// They all take the clip's speed.
    ///
    /// `lineUps` is the session's second at each Logbook clip's first frame; a clip not in it has not been
    /// lined up and stays where it is. `lengths` is how long each clip's recording runs, where known: the
    /// session goes later on the timeline rather than have one of its clips end before the video begins,
    /// where nothing of it could play.
    public mutating func seat(
        around anchorID: InputID, at sync: SyncSettings? = nil, lineUps: [UUID: Double],
        lengths: [InputID: Double] = [:]
    ) {
        let before = self
        guard let index = inputs.firstIndex(where: { $0.id == anchorID }),
            (sync ?? inputs[index].sync).playSpeed > 0
        else { return }
        if let sync { inputs[index].sync = sync }
        guard let link = inputs[index].logbookClip, let start = lineUps[link.clipID] else { return }

        seatClips(of: link.sessionID, on: inputs[index].playedSync.syncOfData(whereFirstFrameIsAt: start), lineUps)
        let shift = secondsToKeepEveryClip(of: link.sessionID, lineUps, lengths)
        if shift > 0 {
            for clip in inputs.indices where isPlaced(clip, in: link.sessionID, lineUps) {
                inputs[clip].sync.offsetInProject += shift
            }
        }
        let session = inputs[index].playedSync.syncOfData(whereFirstFrameIsAt: start)
        seatData(of: link.sessionID, on: session, before: before)
    }

    /// Takes the Logbook's line-up of a session: its first clip that has one stays where it is on the
    /// timeline, so what is placed in project time — markers, segments, retimes — keeps its picture.
    /// Returns the clips whose line-up moved, for the driver to be told; nothing at all is changed when
    /// the project had it already.
    @discardableResult
    public mutating func follow(
        _ sessionID: UUID, lineUps: [UUID: Double], lengths: [InputID: Double] = [:]
    ) -> [LineUpChange] {
        let known = clips(following: sessionID).filter { $0.logbookClip.map { lineUps[$0.clipID] != nil } ?? false }
        guard let first = known.first else { return [] }
        let old = self.lineUps(ofSession: sessionID)
        seat(around: first.id, lineUps: lineUps, lengths: lengths)
        let new = self.lineUps(ofSession: sessionID)
        return known.compactMap { clip in
            guard let id = clip.logbookClip?.clipID, let was = old[id], let now = new[id],
                abs(now - was) > SyncSettings.seatTolerance
            else { return nil }
            return LineUpChange(input: clip.id, seconds: now - was)
        }
    }

    /// The earliest the clip may be put on the timeline by hand: where the first clip of its session, which
    /// moves with it, is at the start. 0 for a clip that moves alone.
    public func leastOffset(ofClip id: InputID, lineUps: [UUID: Double]) -> Double {
        guard let link = input(id)?.logbookClip, lineUps[link.clipID] != nil else { return 0 }
        var seated = self
        seated.seat(around: id, lineUps: lineUps)
        let offsets = seated.inputs.indices.filter { seated.isPlaced($0, in: link.sessionID, lineUps) }
            .map { seated.inputs[$0].sync.offsetInProject }
        guard let earliest = offsets.min(), let own = seated.input(id)?.sync.offsetInProject else { return 0 }
        return own - earliest
    }

    // MARK: - The steps

    private func isPlaced(_ index: Int, in sessionID: UUID, _ lineUps: [UUID: Double]) -> Bool {
        guard let link = inputs[index].logbookClip, link.sessionID == sessionID else { return false }
        return lineUps[link.clipID] != nil
    }

    /// Moves each placed clip to where the session, running as `session`, has its first frame.
    private mutating func seatClips(of sessionID: UUID, on session: SyncSettings, _ lineUps: [UUID: Double]) {
        for index in inputs.indices {
            guard let link = inputs[index].logbookClip, link.sessionID == sessionID, let start = lineUps[link.clipID]
            else { continue }
            let clip = inputs[index].playedSync
            guard !clip.syncOfData(whereFirstFrameIsAt: start).isInStep(with: session) else { continue }
            inputs[index].sync.playSpeed = session.playSpeed
            inputs[index].sync.offsetInProject = session.projectTime(forInputTime: start + clip.startPositionInInput)
        }
    }

    /// How much later the session has to be for every placed clip to play at all.
    private func secondsToKeepEveryClip(
        of sessionID: UUID, _ lineUps: [UUID: Double], _ lengths: [InputID: Double]
    ) -> Double {
        var shift = 0.0
        for index in inputs.indices where isPlaced(index, in: sessionID, lineUps) {
            let clip = inputs[index]
            guard let length = lengths[clip.id] else { continue }
            let played = clip.playedSeconds(ofLength: length)
            // A clip trimmed to nothing is not one that its place could save.
            if played > 0, clip.sync.offsetInProject + played <= SyncSettings.seatTolerance {
                shift = max(shift, -clip.sync.offsetInProject)
            }
        }
        return shift
    }

    /// Puts the session's data on `session`, and what rides with it or with a clip beside it.
    private mutating func seatData(of sessionID: UUID, on session: SyncSettings, before: Project) {
        let own = before.data(following: sessionID).first?.sync
        let moved = own.map { session.inputTimeAtProjectStart - $0.inputTimeAtProjectStart }
        let clips = before.clips(following: sessionID)
        for index in inputs.indices {
            guard let settings = inputs[index].dataSettings else { continue }
            var place: SyncSettings?
            if settings.logbookEntryID == sessionID {
                place = session
            } else if settings.joinedLogbookEntryID == sessionID {
                // One still where it was added has not been lined up with the first file yet.
                if let own, let moved, inputs[index].sync.playSpeed == own.playSpeed, inputs[index].sync != .identity {
                    let start = inputs[index].sync.inputTimeAtProjectStart + moved
                    place = SyncSettings(
                        startPositionInInput: start + session.offsetInProject * session.playSpeed,
                        offsetInProject: session.offsetInProject, playSpeed: session.playSpeed)
                }
            } else if let clip = clips.first(where: { inputs[index].isTelemetry(of: $0) }) {
                place = input(clip.id)?.playedSync
            }
            if let place, !inputs[index].sync.isInStep(with: place) { inputs[index].sync = place }
        }
    }
}

extension Input {
    /// Whether this data was recorded by the camera of `clip`, whose place it shares: embedded in the
    /// clip's own file, or a log beside it put in step with it.
    fileprivate func isTelemetry(of clip: Input) -> Bool {
        sync.isInStep(with: clip.playedSync) && (source == clip.source || sync != .identity)
    }
}

extension VideoTrimming {
    /// `headTrimmed` for a clip in step with others: pulled out past its first frame it stops there, where
    /// `headTrimmed` goes on moving the clip and leaves the picture behind.
    public static func headTrimmedInStep(_ sync: SyncSettings, toProjectTime time: Double) -> SyncSettings {
        let speed = max(sync.playSpeed, 0.001)
        let firstFrame = sync.offsetInProject - sync.startPositionInInput / speed
        let head = max(time, 0, firstFrame)
        var result = sync
        result.startPositionInInput += (head - sync.offsetInProject) * speed
        result.offsetInProject = head
        return result
    }
}
