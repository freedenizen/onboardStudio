import Foundation

/// What a video that an earlier version saved asks of a data file, once (#935): how the video works on it is not how its
/// session is worked on in the Logbook, and nobody has said which of the two it is to be.
public struct ProcessingQuestion: Hashable, Sendable {
    /// The data file, and the other halves of it where it was split: one file of one session, worked on in one way, and
    /// so one question with one answer.
    public let inputs: [InputID]
    public let session: UUID
    /// What the two have otherwise.
    public let parts: [ProcessingPart]
    /// Whether the video smooths or resamples the positions now. Either answer leaves them as recorded from then on.
    public let movesPositions: Bool
    /// Whether the session sets something itself, which saving the video's to it replaces.
    public let replacesOwn: Bool
    /// The calculated fields the video does not have and gets whatever is answered, from the session's car or from all
    /// sessions: a session has no way to do without one.
    public let arriving: [String]
    /// Whether saving the video's to the session has the video read anything otherwise than the Logbook's does. Where
    /// it does not, saving would only cut the session off from what its car is given later, and is not offered.
    public let canSave: Bool

    /// What the question is known by, and called after.
    public var input: InputID { inputs[0] }
}

extension LogbookMappings {
    /// The question of a data file with `settings` of its own that is the session `entry`; `nil` where both have the
    /// same.
    ///
    /// Also where the video then smooths or resamples and the two differ only in what that does to the positions:
    /// there is nothing to choose between, and the video goes on looking as it did.
    func question(_ inputs: [InputID], _ settings: DataInputSettings, of entry: LogbookEntry) -> ProcessingQuestion? {
        func following(_ entry: LogbookEntry) -> DataProcessing {
            var following = settings
            following.takeProcessing(processing(for: entry))
            return following.processing
        }
        let logbooks = following(entry)
        let parts = settings.processing.partsReadOtherwise(than: logbooks)
        guard !parts.isEmpty else { return nil }
        var saved = entry
        saved.ownProcessing = settings.processing.asOneLevel
        let own = Set(settings.calculatedFields.map(\.name))
        return ProcessingQuestion(
            inputs: inputs, session: entry.id, parts: parts, movesPositions: settings.worksOnSamples,
            replacesOwn: !entry.ownProcessing.isEmpty,
            arriving: processing(forCar: entry.car).calculatedFields.map(\.name).filter { !own.contains($0) },
            canSave: !following(saved).partsReadOtherwise(than: logbooks).isEmpty)
    }

    /// What is in force for a session that `edit` was written on; `nil` when `entry`, as the Logbook has it now, did not
    /// take it. A video is not to follow then: it would be read another way.
    public func processing(for entry: LogbookEntry, ifItTook edit: LogbookMappingEdit) -> DataProcessing? {
        entry.ownProcessing == edit.processing?.new ? processing(for: entry) : nil
    }
}

extension LogbookMappingEdit {
    /// Gives the session `entry` how a video works on its file with `settings`, in place of what is set for the session
    /// itself. Every setting is said, off as off and as recorded as that, or its car's would show through.
    public init(saving settings: DataInputSettings, to entry: LogbookEntry) {
        self.init(at: .session(entry.id), from: entry.ownProcessing, to: settings.processing.asOneLevel)
    }
}

extension DataProcessing {
    /// As a level of the Logbook has it, where two fields of one name are one and each comes after those it reads.
    var asOneLevel: DataProcessing { filled(from: DataProcessing()) }

    /// `differences(from:)`, less what is no difference to who reads the file or its settings: a slider's 0.3 s
    /// beside a menu's, and calculated fields listed in another order that are worked out in one no less good.
    func partsReadOtherwise(than other: DataProcessing) -> [ProcessingPart] {
        differences(from: other).filter { part in
            switch part {
            case .setting(let setting):
                return setting.value(in: self).map(setting.name(of:))
                    != setting.value(in: other).map(setting.name(of:))
            case .fields:
                let isInOrder = [self, other].allSatisfy(\.calculatedFields.isEachAfterItsReads)
                return !isInOrder || Set(calculatedFields) != Set(other.calculatedFields)
            }
        }
    }
}

extension Project {
    /// The first data file that a question is due for; `nil` when none is. `files` are the sessions of the data files
    /// that are the Logbook's own, by place or by bytes: one relinked to another file, or whose session this Logbook
    /// does not have, is not asked about, and is once that changes. Nor is another logger's file of a session (#936).
    public func processingQuestion(
        files: [InputID: UUID], in mappings: LogbookMappings, entry: (UUID) -> LogbookEntry?
    ) -> ProcessingQuestion? {
        for input in dataInputs {
            guard let settings = input.dataSettings, settings.isAskedAboutProcessing, !settings.isOtherLogger,
                let session = files[input.id].flatMap(entry)
            else { continue }
            if let question = mappings.question(unansweredParts(with: input.id), settings, of: session) {
                return question
            }
        }
        return nil
    }

    /// Whether any question can be due, which asks nothing of the Logbook.
    public var hasUnansweredProcessing: Bool {
        dataInputs.contains { $0.dataSettings?.isAskedAboutProcessing ?? false }
    }

    /// The data file `id` with the other halves of it, where nobody has answered for it: the same file of the same
    /// session, worked on in the same way. Halves that were given settings of their own each are two questions. Empty
    /// for a file that is answered for.
    public func unansweredParts(with id: InputID) -> [InputID] {
        guard let one = input(id), let settings = one.dataSettings, settings.isAskedAboutProcessing else { return [] }
        return dataInputs.filter { input in
            guard input.source == one.source, let others = input.dataSettings, others.isAskedAboutProcessing else {
                return false
            }
            return others.logbookEntryID == settings.logbookEntryID
                && others.processing.partsReadOtherwise(than: settings.processing).isEmpty
        }.map(\.id)
    }

    /// The driver answered for a data file, or closed the question. A record of that, which Undo does not take back
    /// (`keepingRecords(of:)`).
    public mutating func answerProcessingQuestion(_ id: InputID) {
        let answered = Set(unansweredParts(with: id))
        for index in inputs.indices where answered.contains(inputs[index].id) {
            inputs[index].changeDataSettings { $0.isProcessingUnanswered = false }
        }
    }

    /// Changes what a data file has of its own. To set it here is to choose the video's own, and answers the question.
    /// Nothing for a file that follows the Logbook, whose settings are not the video's to change.
    public mutating func changeOwnProcessing(_ id: InputID, _ change: (inout DataInputSettings) -> Void) {
        guard let index = inputs.firstIndex(where: { $0.id == id }), let settings = inputs[index].dataSettings,
            !settings.followsLogbookProcessing
        else { return }
        var changed = settings
        change(&changed)
        guard changed != settings else { return }
        answerProcessingQuestion(id)
        inputs[index].changeDataSettings(change)
    }

    /// Takes over from `current` which questions have been answered: for the halves of a file that are not in it, too.
    mutating func keepAnswers(of current: Project) {
        for id in dataInputs.map(\.id) where input(id)?.dataSettings?.isProcessingUnanswered == true {
            if current.input(id)?.dataSettings?.isProcessingUnanswered == false { answerProcessingQuestion(id) }
        }
        for id in dataInputs.map(\.id) where input(id)?.dataSettings?.isLineUpUnanswered == true {
            if current.input(id)?.dataSettings?.isLineUpUnanswered == false { answerLineUpQuestion(id) }
        }
    }
}

extension DataInputSettings {
    /// Whether it is still to be asked whose processing the file is to have.
    var isAskedAboutProcessing: Bool { isProcessingUnanswered && !followsLogbookProcessing }
}

// MARK: - The words

extension ProcessingWording {
    /// The file by its name, and in how many parts the video has it.
    private static func named(_ file: String, _ parts: Int) -> String {
        "“\(file)”" + (parts > 1 ? " (in \(parts) parts)" : "")
    }

    /// Two calculated fields by name, the rest counted.
    private static func fields(_ names: [String]) -> String {
        let shown =
            names.count > 3 ? names.prefix(2).map { "“\($0)”" } + ["\(names.count - 2) more"] : names.map { "“\($0)”" }
        return shown.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }

    public static func questionTitle(_ file: String, parts: Int = 1) -> String {
        "\(named(file, parts)) is not worked on as its session is in the Logbook"
    }

    /// What differs, and what each answer does, before one is chosen.
    public static func words(_ question: ProcessingQuestion) -> String {
        let isOne = question.parts.count == 1 && question.parts != [.fields]
        let positions =
            question.movesPositions
            ? ", and smoothing and resampling leave the positions as recorded, so the map’s line and the lap times can "
                + "change" : ""
        let close = "Close this to keep the video as it is."
        guard question.canSave else {
            let why =
                question.arriving.isEmpty
                ? "Its calculated fields are worked out in another order there."
                : "Its car or all sessions have \(fields(question.arriving)) there, which a session cannot leave out."
            return "\(why) Use the Logbook’s, and the video then follows the session\(positions). \(close)"
        }
        let place = question.replacesOwn ? " in place of its own" : ""
        let arriving =
            question.arriving.isEmpty
            ? ""
            : " \(fields(question.arriving)) \(question.arriving.count == 1 ? "comes" : "come") either way, from its "
                + "car or all sessions."
        return
            "\(names(question.parts)) \(isOne ? "is" : "are") set another way there. Use the Logbook’s, or save this "
            + "video’s to the session\(place): the video then follows the session\(positions).\(arriving) \(close)"
    }

    /// The driver had the file follow. `before`: the settings it had of its own.
    public static func follows(_ file: String, session: String, before: DataInputSettings, parts: Int = 1) -> String {
        "\(named(file, parts)) is worked on as its session is in the Logbook now: \(session)."
            + (before.worksOnSamples ? " \(positionsAreBack)" : "")
    }

    private static let positionsAreBack =
        "Its positions are as recorded again, so the map’s line and the lap times can have changed."

    /// The session took the video's settings. The video's Undo does not take that back.
    public static func saved(_ question: ProcessingQuestion, file: String, session: String) -> String {
        [
            "The session \(session) has this video’s processing now, and "
                + "\(named(file, question.inputs.count)) follows it.",
            question.movesPositions ? positionsAreBack : nil,
            question.arriving.isEmpty
                ? nil : "It has \(fields(question.arriving)) as well, which its car or all sessions have.",
            "Undo in the video does not take it from the session: choose Session ▸ Map Attributes… in the Logbook, and "
                + "Undo there, before you quit.",
        ].compactMap(\.self).joined(separator: " ")
    }

    public static func keepsOwn(_ file: String, parts: Int = 1) -> String {
        "\(named(file, parts)) keeps its own processing in this video. Its inspector has As in the Logbook under "
            + "Processing."
    }

    public static let notSaved =
        "The Logbook could not take this video’s processing, so the video keeps it and does not follow the Logbook."

    public static let useHelp = "Work on this file as its session is in the Logbook, from now on"
    public static let saveHelp =
        "Set this video’s processing for the session in the Logbook, where Coaching and every other video that follows "
        + "the session then have it too"
    public static let keep = "Keep This Video’s Own Processing"
    public static let keepHelp = "Keep the video as it is, and do not ask again"
}
