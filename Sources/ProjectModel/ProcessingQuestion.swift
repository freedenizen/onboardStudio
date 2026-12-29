import Foundation

/// What a video that an earlier version saved asks of a data file, once (#935): how the video works on it is not how its
/// session is worked on in the Logbook, and nobody has said which of the two it is to be.
public struct ProcessingQuestion: Hashable, Sendable {
    public let input: InputID
    public let session: UUID
    /// What the two have otherwise.
    public let parts: [ProcessingPart]
    /// Whether the video smooths or resamples the positions now. Either answer leaves them as recorded from then on.
    public let movesPositions: Bool
    /// Whether the session sets something itself, which saving the video's to it replaces.
    public let replacesOwn: Bool
    /// The calculated fields the video does not have and gets though its own are saved, from the session's car or from
    /// all sessions: a session has no way to do without one.
    public let arriving: [String]
}

extension LogbookMappings {
    /// The question of a data file with `settings` of its own that is the session `entry`; `nil` where both have the
    /// same.
    ///
    /// Also where the video then smooths or resamples and the two differ only in what that does to the positions:
    /// there is nothing to choose between, and the video goes on looking as it did.
    func question(_ input: InputID, _ settings: DataInputSettings, of entry: LogbookEntry) -> ProcessingQuestion? {
        var following = settings
        following.takeProcessing(processing(for: entry))
        let parts = settings.processing.partsReadOtherwise(than: following.processing)
        guard !parts.isEmpty else { return nil }
        let own = Set(settings.calculatedFields.map(\.name))
        return ProcessingQuestion(
            input: input, session: entry.id, parts: parts, movesPositions: settings.worksOnSamples,
            replacesOwn: !entry.ownProcessing.isEmpty,
            arriving: processing(forCar: entry.car).calculatedFields.map(\.name).filter { !own.contains($0) })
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
                let isInOrder = [self, other].allSatisfy { $0.asOneLevel.calculatedFields == $0.calculatedFields }
                return !isInOrder || Set(calculatedFields) != Set(other.calculatedFields)
            }
        }
    }
}

extension Project {
    /// The first data file that a question is due for; `nil` when none is. `files` are the sessions of the data files
    /// that are the Logbook's own, by place or by bytes: one relinked to another file, or whose session this Logbook
    /// does not have, is not asked about, and is once that changes.
    public func processingQuestion(
        files: [InputID: UUID], in mappings: LogbookMappings, entry: (UUID) -> LogbookEntry?
    ) -> ProcessingQuestion? {
        for input in dataInputs {
            guard let settings = input.dataSettings, settings.isProcessingUnanswered,
                !settings.followsLogbookProcessing,
                let session = files[input.id].flatMap(entry)
            else { continue }
            if let question = mappings.question(input.id, settings, of: session) { return question }
        }
        return nil
    }

    /// Whether any question can be due, which asks nothing of the Logbook.
    public var hasUnansweredProcessing: Bool {
        dataInputs.contains {
            $0.dataSettings.map { $0.isProcessingUnanswered && !$0.followsLogbookProcessing } ?? false
        }
    }

    /// The driver answered for a data file, or closed the question. A record of that, which Undo does not take back
    /// (`keepingRecords(of:)`).
    public mutating func answerProcessingQuestion(_ id: InputID) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].changeDataSettings { $0.isProcessingUnanswered = false }
    }

    /// Takes over from `current` which questions have been answered.
    mutating func keepAnswers(of current: Project) {
        for index in inputs.indices where inputs[index].dataSettings?.isProcessingUnanswered == true {
            guard current.input(inputs[index].id)?.dataSettings?.isProcessingUnanswered == false else { continue }
            inputs[index].changeDataSettings { $0.isProcessingUnanswered = false }
        }
    }
}

// MARK: - The words

extension ProcessingWording {
    public static func questionTitle(_ file: String) -> String {
        "“\(file)” is not worked on as its session is in the Logbook"
    }

    /// What differs, and what each answer does, before one is chosen.
    public static func words(_ question: ProcessingQuestion) -> String {
        let isOne = question.parts.count == 1 && question.parts != [.fields]
        let place = question.replacesOwn ? " in place of its own" : ""
        let positions =
            question.movesPositions
            ? ", and smoothing and resampling leave the positions as recorded, so the map’s line and the lap times can "
                + "change" : ""
        return
            "\(names(question.parts)) \(isOne ? "is" : "are") set another way there. Use the Logbook’s, or save this "
            + "video’s to the session\(place): the video then follows the session\(positions). Close this to keep the "
            + "video as it is."
    }

    /// The driver had the file follow. `before`: the settings it had of its own.
    public static func follows(_ file: String, session: String, before: DataInputSettings) -> String {
        follows(file, session: session) + (before.worksOnSamples ? " \(positionsAreBack)" : "")
    }

    private static let positionsAreBack =
        "Its positions are as recorded again, so the map’s line and the lap times can have changed."

    /// The session took the video's settings. The video's Undo does not take that back.
    public static func saved(_ question: ProcessingQuestion, file: String, session: String) -> String {
        let fields = question.arriving.map { "“\($0)”" }.formatted(.list(type: .and).locale(Locale(identifier: "en")))
        return [
            "The session \(session) has this video’s processing now, and “\(file)” follows it.",
            question.movesPositions ? positionsAreBack : nil,
            question.arriving.isEmpty
                ? nil : "It has \(fields) as well, which its car or all sessions have.",
            "Undo in the video does not take it from the session: choose Session ▸ Map Attributes… in the Logbook, and "
                + "Undo there, before you quit.",
        ].compactMap(\.self).joined(separator: " ")
    }

    public static func keepsOwn(_ file: String) -> String {
        "“\(file)” keeps its own processing in this video. Its inspector has As in the Logbook under Processing."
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
