import Foundation
import TelemetryKit

/// The corners marked as traffic or a flag in a video that does not follow its session's (#937), beside those: what it is
/// asked about once they differ, and what can be changed over later.
public struct TrafficQuestion: Hashable, Sendable {
    /// The session's file in the video, and the other halves of it where it was split.
    public let inputs: [InputID]
    public let session: UUID
    /// Marked in the video.
    public let own: [TrafficSpan]
    /// Laps left out in the video, before the Logbook had the session, that count there.
    public let ownLaps: [LapMark]
    /// Marked on the session.
    public let sessions: [TrafficSpan]

    /// Whether the picture would be another with the session's.
    public var differs: Bool { !own.marksTheSame(as: sessions) }

    /// Whether the video has something for the session to take. Not laps alone, where the session has corners marked and
    /// the video none: the video follows once it is saved, and would leave those out.
    public var canSave: Bool { own.isEmpty ? !ownLaps.isEmpty && sessions.isEmpty : differs || !ownLaps.isEmpty }
}

extension [TrafficSpan] {
    /// Whether the same stretches are marked as the same, whenever each was.
    func marksTheSame(as others: [TrafficSpan]) -> Bool {
        func said(_ spans: [TrafficSpan]) -> Set<TrafficSpan> {
            let nobody = UUID(uuid: UUID_NULL)
            return Set(spans.map { TrafficSpan(id: nobody, start: $0.start, end: $0.end, kind: $0.kind) })
        }
        return said(self) == said(others)
    }
}

extension Project {
    /// The marks of the data file `id` and of its session, while the file is read with the video's own; `nil` for one
    /// that follows its session, or is none's. `entry` gives a session of the Logbook, `nil` for one it does not have.
    public func ownTraffic(of id: InputID, entry: (UUID) -> LogbookEntry?) -> TrafficQuestion? {
        guard let session = sessionNotFollowed(id), let entry = entry(session) else { return nil }
        let halves = dataInputs.map(\.id).filter { sessionNotFollowed($0) == session }
        let own = coaching.flatMap { halves.contains($0.dataInputID) ? $0 : nil }
        return TrafficQuestion(
            inputs: halves, session: session, own: own?.traffic ?? [],
            ownLaps: (own?.lapMarks ?? []).filter { mark in !entry.lapMarks.contains { $0.time == mark.time } },
            sessions: entry.traffic)
    }

    /// The question that is due; `nil` when none is. It comes when the two first differ, which for a video with nothing
    /// marked is when a corner is marked on its session: until then there is nothing to choose, and to follow unasked
    /// would let a later mark change a saved video.
    public func trafficQuestion(entry: (UUID) -> LogbookEntry?) -> TrafficQuestion? {
        for input in dataInputs {
            guard let session = sessionNotFollowed(input.id), !answeredTraffic.contains(session),
                let question = ownTraffic(of: input.id, entry: entry), question.differs || question.canSave
            else { continue }
            return question
        }
        return nil
    }

    /// The driver answered for a session, or closed the question. A record of that, which Undo does not take back
    /// (`keepingRecords(of:)`).
    public mutating func answerTrafficQuestion(_ session: UUID) {
        if !answeredTraffic.contains(session) { answeredTraffic.append(session) }
    }

    /// Has the files of `question` read with the marks of their session from now on, `marks` as it has them. The laps
    /// left out here stay in the file, where `question` had some, unless the session `took` them.
    public mutating func useSessionTraffic(_ question: TrafficQuestion, marks: [TrafficSpan], took: Bool) {
        for index in inputs.indices where question.inputs.contains(inputs[index].id) {
            inputs[index].changeDataSettings {
                $0.legacyOwnTraffic = false
                $0.sessionTraffic = marks
            }
        }
        guard let id = coaching?.dataInputID, question.inputs.contains(id) else { return }
        coaching?.traffic = []
        coaching?.dismissedTraffic = []
        if took { coaching?.lapMarks = [] }
    }

    /// The session of a data file that is read with the video's own marks all the same.
    private func sessionNotFollowed(_ id: InputID) -> UUID? {
        guard let settings = input(id)?.dataSettings, settings.legacyOwnTraffic, !settings.mappingDetached else {
            return nil
        }
        return settings.logbookEntryID
    }
}

extension LogbookEntry {
    /// Takes what was marked in a video of the session, for its own: the corners in place of those it has, and beside
    /// what it has the laps left out and the suggestions said to be wrong. A session that nobody has coached has the
    /// video's lap and comparison too; `lapsAreIts` says that the video numbers the laps as the session does.
    ///
    /// `session` is its file as the Logbook reads it, which laps to leave out need: the best lap, the optimal and the
    /// corners are read again without them (#554).
    public mutating func takeMarks(of video: CoachingSettings, lapsAreIts: Bool, in session: TelemetrySession?) {
        let id = InputID(id)
        var kept =
            coaching ?? (lapsAreIts ? video.beginning(videoOf: id) : CoachingSettings(dataInputID: id))
        kept.dataInputID = id
        if !video.traffic.isEmpty { kept.traffic = video.traffic }
        kept.dismissedTraffic += video.dismissedTraffic.filter { !kept.dismissedTraffic.contains($0) }
        coaching = kept
        guard let session else { return }
        let before = lapMarks
        for lap in session.laps.listed where lapMarks.mark(of: lap) == nil {
            guard let mark = video.lapMarks.mark(of: lap) else { continue }
            lapMarks = lapMarks.marking(lap, as: mark.reason)
        }
        if lapMarks != before { readLaps(of: session) }
    }

    /// Has what was marked as on `other` again, or once more, after it was made as on `now`: only what is still as it
    /// was made, and with the laps left out the figures read without them. What else is chosen in Coaching since stays.
    /// Returns whether there was anything to put back.
    public mutating func putBack(_ other: LogbookEntry, after now: LogbookEntry) -> Bool {
        let before = self
        if coaching == now.coaching {
            coaching = other.coaching
        } else if traffic == now.traffic {
            coaching?.traffic = other.traffic
            coaching?.dismissedTraffic = other.coaching?.dismissedTraffic ?? []
        }
        if lapMarks == now.lapMarks, lapMarks != other.lapMarks {
            // What timed them may have been noted since, and was not this change's.
            let timing = (lapTiming, circuitLineTried)
            self = takingLaps(from: other)
            (lapTiming, circuitLineTried) = timing
            lapMarks = other.lapMarks
        }
        return self != before
    }
}
