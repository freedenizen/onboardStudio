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
        let byInput = lineUpsByInput(ofSession: sessionID)
        var found: [UUID: Double] = [:]
        for clip in clips(following: sessionID) {
            guard let link = clip.logbookClip, found[link.clipID] == nil else { continue }
            found[link.clipID] = byInput[clip.id]
        }
        return found
    }

    /// The same of each input: the parts of a split clip are one recording, and agree only once they follow.
    func lineUpsByInput(ofSession sessionID: UUID) -> [InputID: Double] {
        let clips = clips(following: sessionID)
        guard let first = clips.first else { return [:] }
        let data = data(following: sessionID).first?.sync ?? SyncSettings(playSpeed: first.sync.playSpeed)
        var found: [InputID: Double] = [:]
        for clip in clips { found[clip.id] = clip.playedSync.sessionTimeAtFirstFrame(data: data) }
        return found
    }

    /// Puts the clip `anchorID` at `sync` — where it is, when `nil` — and everything else of its session
    /// in step with it: its other clips move on the timeline, its data takes the place the line-up gives,
    /// a second logger keeps its place beside that data, or has the one its session's line-up gives, and a camera's own telemetry stays with its clip.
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
        seatLoggers()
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
        let old = lineUpsByInput(ofSession: sessionID)
        seat(around: first.id, lineUps: lineUps, lengths: lengths)
        let new = lineUpsByInput(ofSession: sessionID)
        return known.compactMap { clip in
            guard let was = old[clip.id], let now = new[clip.id],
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
    func isTelemetry(of clip: Input) -> Bool {
        sync.isInStep(with: clip.playedSync) && (source == clip.source || sync != .identity)
    }
}

// MARK: - Edits of a clip that follows

extension Input {
    /// `VideoTrimming.headTrimmed` for a clip in step with others: pulled out past its first frame, or past
    /// its own head trim, it stops there, where `headTrimmed` goes on moving the clip and leaves the
    /// picture behind.
    public func headTrimmedInStep(toProjectTime time: Double) -> SyncSettings {
        guard case .video(let settings) = kind else { return sync }
        let played = playedSync
        let speed = max(played.playSpeed, 0.001)
        let earliest = played.offsetInProject - (played.startPositionInInput - (settings.trim.start ?? 0)) / speed
        let head = max(time, 0, earliest)
        var result = played
        result.startPositionInInput += (head - played.offsetInProject) * speed
        result.offsetInProject = head
        return result
    }
}

extension Project {
    /// Changes one input as the driver asked. When it is a clip that follows the Logbook and it plays from
    /// somewhere else after the change — dragged, trimmed, at another speed — the rest of its session goes
    /// with it, by the line-ups the project had: moving a clip on the timeline says nothing of the session.
    public mutating func updateInStep(
        _ id: InputID, lengths: [InputID: Double] = [:], _ change: (inout Input) -> Void
    ) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        let before = inputs[index]
        let lineUps = before.logbookClip.map { self.lineUps(ofSession: $0.sessionID) }
        change(&inputs[index])
        guard let lineUps, inputs[index].logbookClip == before.logbookClip,
            inputs[index].playedSync != before.playedSync
        else { return }
        seat(around: id, lineUps: lineUps, lengths: lengths)
    }

    // MARK: - Clips just added

    /// Clips of one session that overlap by less than this were recorded one after the other.
    static let leastOverlap = 1.0

    /// Lays out clips just added to a session (#930): in step with it, none of them losing its head to the
    /// start of the video when they are all the session has here, and one that ran while an earlier clip
    /// did — a second camera — beside it as picture in picture, since after it, it could not be in step.
    /// One that nothing lines up yet, still where it was added, goes after the rest: over them, it would
    /// hide them. Returns what `follow` does, for the clips that were here before.
    @discardableResult
    public mutating func layOut(
        _ added: Set<InputID>, of sessionID: UUID, lineUps: [UUID: Double], lengths: [InputID: Double]
    ) -> [LineUpChange] {
        var changes: [LineUpChange] = []
        let clips = clips(following: sessionID)
        let known = clips.filter { $0.logbookClip.map { lineUps[$0.clipID] != nil } ?? false }.map(\.id)
        if let first = known.first, let clip = input(first) {
            if added.isSuperset(of: known) {
                var start = clip.sync
                start.offsetInProject = max(0, start.offsetInProject) + leastOffset(ofClip: first, lineUps: lineUps)
                seat(around: first, at: start, lineUps: lineUps, lengths: lengths)
            } else {
                changes = follow(sessionID, lineUps: lineUps, lengths: lengths).filter { !added.contains($0.input) }
            }
        }
        var shown: [Range<Double>] = []
        for id in known {
            guard let span = playedSpan(of: id, lengths) else { continue }
            if added.contains(id), shown.contains(where: { $0.clamped(to: span).length > Self.leastOverlap }) {
                showBesideOthers(id)
            }
            shown.append(span)
        }
        for id in clips.map(\.id) where added.contains(id) && !known.contains(id) {
            let others = videoInputs.filter { $0.id != id }.compactMap { playedSpan(of: $0.id, lengths)?.upperBound }
            guard let index = inputs.firstIndex(where: { $0.id == id }), inputs[index].sync == .identity,
                index > 0, inputs[..<index].contains(where: \.kind.isVideo), let end = others.max()
            else { continue }
            inputs[index].sync.offsetInProject = end
        }
        return changes
    }

    /// Where a clip plays on the timeline; `nil` while its length is not known.
    func playedSpan(of id: InputID, _ lengths: [InputID: Double]) -> Range<Double>? {
        guard let clip = input(id), let length = lengths[id] else { return nil }
        let start = clip.sync.startInProject
        return start..<max(start, clip.sync.offsetInProject + clip.playedSeconds(ofLength: length))
    }

    /// Shows a clip that fills the frame in a corner of it, over the clips that fill it; one the driver or
    /// a template has already given a place keeps it.
    private mutating func showBesideOthers(_ id: InputID) {
        let videos = Set(videoObjects.map(\.id))
        guard let index = displayObjects.firstIndex(where: { $0.inputID == id && videos.contains($0.id) }),
            displayObjects[index].frame == .full, let last = displayObjects.lastIndex(where: { videos.contains($0.id) })
        else { return }
        let corners = LayoutPreset.pictureInPicture.frames(count: 3).compactMap(\.self).dropFirst()
        let taken = Set(displayObjects.map(\.frame))
        guard let corner = corners.first(where: { !taken.contains($0) }) ?? corners.last else { return }
        var object = displayObjects.remove(at: index)
        object.frame = corner
        displayObjects.insert(object, at: last)
    }
}

extension Range where Bound == Double {
    fileprivate var length: Double { upperBound - lowerBound }
}
