import Foundation

/// Edits of several clips or days that are made whole or not at all (#930).
extension Logbook {
    /// Writes edited days. When one cannot be written, those before it are put back as they were.
    private func saveTogether(_ edited: [TrackDay]) throws {
        let before = edited.compactMap { day(id: $0.id) }
        do {
            for day in edited { try saveDay(day) }
        } catch {
            for day in before { try? saveDay(day, keepingModified: true) }
            throw error
        }
    }

    /// Takes a video's own line-up of a session's clips, as if each had been lined up by hand: `lineUps` is
    /// the session's second at each clip's first frame. Answers whether the Logbook has them all now. When it
    /// does not — a clip was removed, given to another session, or is the session's own recording — nothing is
    /// written.
    public func keepLineUps(_ lineUps: [UUID: Double], ofSession sessionID: UUID) throws -> Bool {
        guard let entry = entry(id: sessionID) else { return false }
        var left = lineUps
        var edited: [TrackDay] = []
        for var day in days() {
            var changed = false
            for index in day.clips.indices {
                guard let time = left[day.clips[index].id] else { continue }
                guard day.clips[index].sessionID == sessionID, !day.clips[index].isRecording(of: entry),
                    day.clips[index].lineUpByHand(at: time)
                else { return false }
                left[day.clips[index].id] = nil
                changed = true
            }
            if changed { edited.append(day) }
        }
        guard left.isEmpty, !edited.isEmpty else { return false }
        try saveTogether(edited)
        return true
    }

    /// Gives a clip that belongs to no session to one, as `placed` has it, and puts it on that session's day:
    /// a camera whose clock was wrong had it filed on another, where the session would not show it. Answers the
    /// clip as the Logbook has it now, `nil` when the clip or the session's day is not there.
    public func give(clip id: UUID, toSessionAs placed: ClipRecord) throws -> ClipRecord? {
        guard let sessionID = placed.sessionID, let dayID = entry(id: sessionID)?.trackDayID,
            var target = day(id: dayID), var source = days().first(where: { $0.clips.contains { $0.id == id } }),
            let index = source.clips.firstIndex(where: { $0.id == id })
        else { return nil }
        var clip = source.clips[index]
        clip.assign(toSession: sessionID)
        clip.matchedBy = placed.matchedBy
        clip.lineUp = placed.lineUp
        if source.id == target.id {
            target.clips[index] = clip
            try saveDay(target)
        } else {
            source.clips.remove(at: index)
            target.clips.append(clip)
            try saveTogether([target, source])
        }
        return clip
    }
}
