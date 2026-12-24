import Foundation

/// The time a camera began recording, kept to the fraction of a second (#971). A day's file writes
/// its dates to the whole second, and a clip placed by such a time was up to a second early.
extension ClipRecord {
    /// Whether the time was cut off to the second by a build that kept no more, so that the clip's
    /// file knows it better than the Logbook does.
    public var hasTimeCutOff: Bool { recordedAt != nil && recordedAtSeconds == nil }

    /// Takes the time read again from the clip's file, by the clock named there. `false`, and
    /// nothing changed, unless the clip's own time was cut off and this is that time: by the same
    /// clock and in the same second. A file replaced since never moves the clip.
    @discardableResult
    public mutating func keepTimeReadAgain(_ time: Date, clock: String) -> Bool {
        guard hasTimeCutOff, clock == self.clock else { return false }
        return takeExactTime(time.timeIntervalSince1970)
    }

    /// Makes `seconds` since 1970 the time, when it is in the second `recordedAt` says.
    @discardableResult
    mutating func takeExactTime(_ seconds: Double) -> Bool {
        guard let recordedAt, seconds.isFinite else { return false }
        // Written to the second, a time is rounded down. The margin is for the last bit of a time
        // that is a whole second but for how a `Date` counts.
        let past = seconds - recordedAt.timeIntervalSince1970.rounded(.down)
        guard past > -1e-6, past < 1 + 1e-6 else { return false }
        self.recordedAt = Date(timeIntervalSince1970: seconds)
        recordedAtSeconds = seconds
        return true
    }
}

extension Logbook {
    /// A clip's time as read again from its file, and by which clock.
    public struct ClipTime: Sendable, Equatable {
        public var time: Date
        public var clock: String

        public init(time: Date, clock: String) {
            self.time = time
            self.clock = clock
        }
    }

    /// Keeps the times read again from their files, by clip, and writes each day they changed once.
    /// The days are read here, so an edit made while the files were read is kept, and each keeps
    /// its `modified`: this is what the day always said, not an edit that should win over a copy
    /// edited on another Mac. Returns the days written.
    @discardableResult
    public func keepClipTimes(_ times: [UUID: ClipTime]) throws -> [TrackDay] {
        guard !times.isEmpty else { return [] }
        var written: [TrackDay] = []
        for var day in days() {
            var changed = false
            for index in day.clips.indices {
                guard let read = times[day.clips[index].id] else { continue }
                if day.clips[index].keepTimeReadAgain(read.time, clock: read.clock) { changed = true }
            }
            guard changed else { continue }
            try saveDay(day, keepingModified: true)
            written.append(day)
        }
        return written
    }
}
