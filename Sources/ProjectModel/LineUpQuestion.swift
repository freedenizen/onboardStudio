import Foundation

/// What a video that an earlier version saved asks of the file of a session's other logger, once (#936): it does not lie
/// beside the session's own file as the two are lined up in the Logbook, and nobody has said which of the two it is to be.
public struct LineUpQuestion: Hashable, Sendable {
    /// The logger's file, and the other halves of it where it was split: one place, and so one question.
    public let inputs: [InputID]
    public let session: UUID
    /// The session's own file, beside which it lies.
    public let first: InputID
    /// How the Logbook has the two lined up; `nil` where it has not, and there is nothing of its to use.
    public let logbooks: LoggerLineUp?
    /// How the video has them, for the session to take; `nil` where that is no line-up of two recordings: the one plays
    /// at another speed, or none of the file would fall within the session.
    public let own: LoggerLineUp?
    /// How much later the file shows a moment once it lies as in the Logbook; `nil` where that is not one number.
    public let seconds: Double?

    /// What the question is known by, and called after.
    public var input: InputID { inputs[0] }
}

extension Project {
    /// How the logger's file `id` lies beside its session's own in this video, as a line-up the Logbook could have;
    /// `nil` without that file, or where the two play at different speeds.
    public func lineUpHere(_ id: InputID) -> LoggerLineUp? {
        guard let logger = input(id)?.sync, let own = ownFile(besideLogger: id)?.sync,
            logger.playSpeed == own.playSpeed
        else { return nil }
        let offset = own.inputTimeAtProjectStart - logger.inputTimeAtProjectStart
        return offset.isFinite ? LoggerLineUp(offset: offset, origin: .byHand) : nil
    }

    /// The first logger's file that a question is due for; `nil` when none is. `files` are the data files that are the
    /// Logbook's own, by place or by bytes, as for `processingQuestion(files:in:entry:)`; `record` is the Logbook's of
    /// such a file, and `span` the times it has, where it has been read.
    ///
    /// Of a file that the Logbook has not lined up it asks only where the video has: one that lies where adding it left
    /// it was lined up by nobody.
    public func lineUpQuestion(
        files: [InputID: UUID], record: (Input) -> LogbookEntry.SourceFile?, span: (InputID) -> ClosedRange<Double>?
    ) -> LineUpQuestion? {
        for input in dataInputs {
            guard input.dataSettings?.isAskedAboutLineUp == true, let session = files[input.id],
                let first = ownFile(besideLogger: input.id), let known = record(input)
            else { continue }
            let here = lineUpHere(input.id)
            let seconds = here.flatMap { here in known.lineUp.map { $0.offset - here.offset } }
            if known.lineUp == nil {
                guard input.sync != .identity else { continue }
            } else if let seconds, abs(seconds) < 0.005 {
                // It would say 0.00 s: the same to whoever reads it.
                continue
            }
            let own = here.flatMap { here in
                guard let logger = span(input.id), let session = span(first.id) else { return here }
                let placed = logger.lowerBound + here.offset...logger.upperBound + here.offset
                return placed.overlaps(session) ? here : nil
            }
            guard own != nil || known.lineUp != nil else { continue }
            return LineUpQuestion(
                inputs: unansweredLineUps(with: input.id), session: session, first: first.id, logbooks: known.lineUp,
                own: own, seconds: seconds)
        }
        return nil
    }

    /// Whether any question can be due, which asks nothing of the Logbook.
    public var hasUnansweredLineUp: Bool { dataInputs.contains { $0.dataSettings?.isAskedAboutLineUp ?? false } }

    /// The logger's file `id` with the other halves of it that lie in the same place, where nobody has answered for it.
    /// Empty for a file that is answered for.
    public func unansweredLineUps(with id: InputID) -> [InputID] {
        guard let one = input(id), let settings = one.dataSettings, settings.isAskedAboutLineUp else { return [] }
        return dataInputs.filter { input in
            guard input.source == one.source, let others = input.dataSettings, others.isAskedAboutLineUp else {
                return false
            }
            return others.joinedLogbookEntryID == settings.joinedLogbookEntryID && input.sync.isInStep(with: one.sync)
        }.map(\.id)
    }

    /// The driver answered for a logger's file, or closed the question. A record of that, which Undo does not take back
    /// (`keepingRecords(of:)`).
    public mutating func answerLineUpQuestion(_ id: InputID) {
        let answered = Set(unansweredLineUps(with: id))
        for index in inputs.indices where answered.contains(inputs[index].id) {
            inputs[index].changeDataSettings { $0.isLineUpUnanswered = false }
        }
    }

    /// Whether `change` puts the logger's file `id` elsewhere beside its session's own, which is to choose the video's
    /// line-up and answers the question. Moving the two together is not, nor is moving the session's own.
    public func answersLineUp(_ id: InputID, _ change: (inout Project) -> Void) -> Bool {
        guard input(id)?.dataSettings?.isAskedAboutLineUp == true else { return false }
        var after = self
        change(&after)
        guard let was = lineUpHere(id), let now = after.lineUpHere(id) else {
            return input(id)?.sync != after.input(id)?.sync
        }
        return abs(was.offset - now.offset) > SyncSettings.seatTolerance
    }
}

extension DataInputSettings {
    /// Whether it is still to be asked whose line-up the file is to have.
    var isAskedAboutLineUp: Bool { isLineUpUnanswered && isOtherLogger && !followsLogbookLineUp }
}

// MARK: - The words

extension LoggerFollowingWording {
    private static func named(_ file: String, _ parts: Int) -> String {
        "“\(file)”" + (parts > 1 ? " (in \(parts) parts)" : "")
    }

    public static func questionTitle(_ question: LineUpQuestion, file: String) -> String {
        let name = named(file, question.inputs.count)
        return question.logbooks == nil
            ? "\(name) is lined up in this video and not in the Logbook"
            : "\(name) is not lined up as its session is in the Logbook"
    }

    /// Where the Logbook has the file, and what each answer does, before one is chosen. `first` is the session's own
    /// file, as the video names it.
    public static func words(_ question: LineUpQuestion, first: String) -> String {
        let close = "Close this to keep the video as it is."
        guard let logbooks = question.logbooks else {
            return
                "The Logbook has the file with its session, and does not read it until the two are lined up. Save this "
                + "video’s line-up to the session, and the video then follows the session. \(close)"
        }
        let place =
            question.seconds.map { " and is \(seconds($0)) \($0 > 0 ? "later" : "earlier") than here" }
            ?? ", and plays at the same speed"
        let there = "It is lined up with “\(first)” \(how(logbooks)) there\(place)."
        guard question.own != nil else {
            return "\(there) Use the Logbook’s, and the video then follows the session. \(close)"
        }
        return
            "\(there) Use the Logbook’s, or save this video’s to the session in its place: the video then follows the "
            + "session. \(close)"
    }

    /// The session took the video's line-up. The video's Undo does not take that back.
    public static func saved(_ question: LineUpQuestion, file: String, session: String) -> String {
        "The session \(session) has this video’s line-up now, and \(named(file, question.inputs.count)) follows it. "
            + "Undo in the video does not take it from the session: choose Edit ▸ Undo in the Logbook, before you quit."
    }

    public static func keepsOwn(_ file: String, parts: Int = 1) -> String {
        "\(named(file, parts)) keeps its own line-up in this video. Its inspector has As in the Logbook under "
            + "Synchronization."
    }

    public static let notSaved =
        "The Logbook could not take this video’s line-up, so the video keeps it and does not follow the Logbook."
    public static let useHelp = "Put this file where its session has it in the Logbook, from now on"
    public static let saveHelp =
        "Line the two files up in the Logbook as they are in this video. Coaching and every other video that follows "
        + "the session then have it too"
    public static let keep = "Keep This Video’s Own Line-Up"
    public static let keepHelp = "Keep the video as it is, and do not ask again"
}
