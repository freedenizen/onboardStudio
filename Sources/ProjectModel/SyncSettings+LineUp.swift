/// Between the Logbook's way of saying where a recording is — the session's own seconds at its
/// first frame (`ClipRecord.start(inSession:)`) — and the editor's, a sync for the video and one for
/// its data (#928).
extension SyncSettings {
    /// The sync of the data beside a video whose sync is this one, when the recording's first frame
    /// is at `sessionTime` in the data: the data follows the video's place, trim and speed, as every
    /// line-up in the editor makes it.
    public func syncOfData(whereFirstFrameIsAt sessionTime: Double) -> SyncSettings {
        SyncSettings(
            startPositionInInput: sessionTime + startPositionInInput, offsetInProject: offsetInProject,
            playSpeed: playSpeed)
    }

    /// The data's second at the recording's first frame, from the sync of the video, this one, and
    /// the data's. The two need not start together. `nil` when they run at different speeds: then
    /// they pass each other, and no one second lines them up.
    public func sessionTimeAtFirstFrame(data: SyncSettings) -> Double? {
        guard playSpeed > 0, playSpeed == data.playSpeed else { return nil }
        let start =
            data.startPositionInInput - startPositionInInput + (offsetInProject - data.offsetInProject) * playSpeed
        return start.isFinite ? start : nil
    }
}
