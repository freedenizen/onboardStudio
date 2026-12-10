import ProjectModel

/// What the editor shows at the playhead, followed at segment boundaries rather than on every
/// tick of playback (#279).
extension EditorModel {
    /// The segment in effect at the playhead: visibility, position and opacity edits go there.
    var editingSegment: Segment? { project.timeline.segment(at: playheadResolutionTime) }
    /// Objects as they appear at the playhead.
    var resolvedObjects: [DisplayObject] { project.displayObjects(at: playheadResolutionTime) }
    /// One object as it appears at the playhead, without resolving all the others: the sidebar
    /// asks this once per row.
    func resolvedObject(_ id: DisplayObjectID) -> DisplayObject? {
        project.displayObject(id).map { project.timeline.resolve([$0], at: playheadResolutionTime)[0] }
    }

    /// Called on every move of the playhead and every change to the project; writes only when the
    /// segment in effect changes, so nothing that reads it redraws in between.
    func followPlayhead() {
        let time = project.timeline.resolutionTime(at: currentTime)
        if time != playheadResolutionTime { playheadResolutionTime = time }
    }

    /// Every move of the playhead: what is resolved at it, and where it was left (#820).
    func playheadDidMove() {
        followPlayhead()
        playheadMoved()
    }

    /// A move while stopped is remembered half a second after the last one.
    func playheadMoved() {
        guard !preview.isPlaying, preview.pendingSeek == nil else { return }
        preview.remembering?.cancel()
        preview.remembering = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.rememberPlayhead()
        }
    }

    /// Remembers where the playhead is, for the next time this project opens: when playback stops,
    /// on a move while stopped, and as the window goes. Outside the project, so moving the
    /// playhead never marks it edited. Not before the project has a picture and has been put back
    /// where it was, or its start would be remembered over that place.
    func rememberPlayhead() {
        guard preview.pendingSeek == nil, preview.compiled != nil, !preview.isPlaying, let url = savedURL else {
            return
        }
        PlayheadMemory.app.remember(currentTime, for: url)
    }
}
