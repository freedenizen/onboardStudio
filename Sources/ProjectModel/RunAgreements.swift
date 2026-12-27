import Foundation

/// The start and the finish of a course in a video and in the Logbook (#934). They are set in the video and kept on
/// the session, so both can have changed: a window remembers what the two last agreed on, and only what was changed
/// in the video since goes to the Logbook.
///
/// A file with laps of its own takes nothing from there, and need not agree with its session at all: for one it is
/// what the video had when the window opened (#1014).
public struct RunAgreements: Equatable, Sendable {
    /// `nil` is an agreement too: that the file is timed in laps.
    private var agreed: [InputID: RunLines?] = [:]
    /// Whether each file followed the Logbook's laps when it was last looked at.
    private var followed: [InputID: Bool] = [:]

    public enum Step: Sendable, Equatable {
        case none
        /// The video's go to the Logbook: they were changed here.
        case write
        /// The Logbook's come to the video: a session placed in runs elsewhere, or a video just opened.
        case take
    }

    public init() {}

    /// Takes in the video's files after each change of the document, the opening included. Lines a file with laps of its
    /// own is opened with were not placed in this window; nor were those it has when it begins or stops to follow the
    /// Logbook, which taking the Logbook's laps, an Undo of that and another file in its place do.
    ///
    /// Returns whether a file has begun or stopped to follow since the last look.
    @discardableResult
    public mutating func look(at project: Project) -> Bool {
        var turned = false
        for input in project.dataInputs {
            guard let settings = input.dataSettings else { continue }
            let follows = settings.followsLogbookLaps
            let before = followed.updateValue(follows, forKey: input.id)
            if before.map({ $0 != follows }) ?? !follows { agree(on: RunLines(settings), of: input.id) }
            if let before, before != follows { turned = true }
        }
        return turned
    }

    /// Whether the lines of a file with laps of its own, `video` now, were changed since.
    public func isChanged(_ input: InputID, video: RunLines?) -> Bool { agreed[input].map { $0 != video } ?? false }

    /// `session` is the one `input` follows, as the Logbook has it. While that does not say what times it, the video's
    /// are all there is. It says so whether or not its circuit's definition can be read.
    public func step(of input: InputID, video: RunLines?, session: LogbookEntry) -> Step {
        if video == session.runLines { return .none }
        guard session.saysWhatTimesIt else { return .write }
        guard let last = agreed[input] else { return .take }
        return video == last ? .take : .write
    }

    /// The two have the same lines now.
    public mutating func agree(on lines: RunLines?, of input: InputID) { agreed[input] = .some(lines) }
}

extension DataInputSettings {
    /// Edits the line at `path`; nothing where there is none any more. What was typed for the finish of runs can arrive
    /// when the file has just been put back to laps, and is not to put it in runs again.
    public mutating func editLine(
        _ path: WritableKeyPath<DataInputSettings, LapLineSpec?>, _ change: (inout LapLineSpec) -> Void
    ) {
        guard var line = self[keyPath: path] else { return }
        change(&line)
        self[keyPath: path] = line
    }
}

/// The starts and finishes a video took from the Logbook since it was opened (#934). Taking them is no step of Undo,
/// and a step from before restores the whole project, with the lines the session had then. Those are not to go to the
/// Logbook as if they had just been placed: the video takes the session's again, as it does its other laps.
public struct TakenRunLines: Equatable, Sendable {
    private struct Taking: Equatable, Sendable {
        let session: UUID
        let moment: Int
    }
    private var files: [InputID: Taking] = [:]

    public init() {}

    /// `after` is `before` with what its files took. `moment` counts the document's changes, as for `DataEnrolments`.
    public mutating func record(from before: Project, to after: Project, at moment: Int) {
        for input in after.dataInputs {
            guard let settings = input.dataSettings, let session = settings.logbookEntryID,
                let was = before.input(input.id)?.dataSettings, RunLines(was) != RunLines(settings)
            else { continue }
            files[input.id] = Taking(session: session, moment: moment)
        }
    }

    /// Of the project a step kept at `moment`, the files that had not taken their lines yet, with those they had:
    /// what the two agreed on (`RunAgreements.agree(on:of:)`), and no change made here.
    public func outOfDate(in kept: Project, from moment: Int) -> [InputID: RunLines?] {
        var lines: [InputID: RunLines?] = [:]
        for (id, taking) in files where taking.moment > moment {
            guard let settings = kept.input(id)?.dataSettings, settings.followsLogbookLaps,
                settings.logbookEntryID == taking.session
            else { continue }
            lines[id] = .some(RunLines(settings))
        }
        return lines
    }
}
