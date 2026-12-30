import Foundation

/// How the data of a video is worked on, when that is its session's in the Logbook (#935): the settings of a data file
/// that says so (`DataInputSettings.followsLogbookProcessing`) are the video's own copy of what is in force there.
extension DataInputSettings {
    /// Whether the Logbook's settings replace the copy the file is read with.
    public var takesLogbookProcessing: Bool { followsLogbookProcessing && !processingDetached }

    /// Whether anything is averaged or read at another rate.
    public var worksOnSamples: Bool { smoothingSeconds > 0 || (resampleHertz ?? 0) > 0 }

    /// Whether the positions and the distance stay as recorded, whatever is done with the rest: for a file that
    /// has its settings from the Logbook, also one that keeps the last it had, as the Logbook reads it so.
    public var leavesPositionsAsRecorded: Bool { positionsAsRecorded || followsLogbookProcessing }

    /// Whether the file gives one session with its positions as recorded and without: whose settings it has, the
    /// Logbook's or its own, is then nothing to read it again for.
    ///
    /// As recorded reaches more than the positions, so it takes more than nothing smoothed. Without a speed worked out
    /// from the positions, a file that has none still has the one they give noted as recorded, by which runs are told
    /// apart; and with calculated fields the GPS is rated before they are worked out, as one can have the name of what
    /// a receiver says. Asked of the settings alone, so a file neither matters to is read again for nothing.
    public var readsAlikeAsRecorded: Bool {
        !worksOnSamples && deriveSpeedFromPosition && calculatedFields.isEmpty
    }

    /// How the file is worked on, with every setting said: what a pop-up or a row shows of it.
    public var processing: DataProcessing {
        DataProcessing(
            deriveSpeedFromPosition: deriveSpeedFromPosition, deriveHeadingFromPosition: deriveHeadingFromPosition,
            resampleHertz: resampleHertz ?? 0, smoothingSeconds: smoothingSeconds, calculatedFields: calculatedFields)
    }

    /// Whether something of it was set for this file in the video.
    public var hasOwnProcessing: Bool {
        !followsLogbookProcessing && !processing.differences(from: DataInputSettings().processing).isEmpty
    }

    /// Has the file follow its session from here on, with `processing`, which is in force there, its copy.
    public mutating func followProcessing(_ processing: DataProcessing) {
        (followsLogbookProcessing, processingDetached) = (true, false)
        takeProcessing(processing)
    }
}

/// A data file whose copy of the Logbook's processing has been replaced (#935), and what of it is another since.
public struct ProcessingRefresh: Hashable, Sendable {
    public var input: InputID
    public var parts: [ProcessingPart]
}

extension [ProcessingRefresh] {
    /// Whether the video is marked edited for them: not for files `added` since it was last saved, which have marked
    /// it already.
    public func marksEdited(added: Set<InputID>) -> Bool { !allSatisfy { added.contains($0.input) } }
}

/// What can be set of how data is worked on, in the order it is shown.
public enum ProcessingPart: Hashable, Sendable {
    case setting(ProcessingSetting)
    case fields
}

extension DataProcessing {
    /// What the two, each with every setting said, have otherwise.
    func differences(from other: DataProcessing) -> [ProcessingPart] {
        ProcessingSetting.allCases.filter { $0.value(in: self) != $0.value(in: other) }.map(ProcessingPart.setting)
            + (calculatedFields == other.calculatedFields ? [] : [.fields])
    }
}

extension Project {
    /// Takes the settings in force in the Logbook for every data file that follows them. `inForce` is asked for a
    /// session of the Logbook, and gives `nil` for one it does not have: the file keeps its copy.
    ///
    /// It is no step of Undo, as with the mapping (`followMappings(_:)`): the Logbook's own Undo takes them back.
    public mutating func followProcessing(_ inForce: (UUID) -> DataProcessing?) -> [ProcessingRefresh] {
        var changes: [ProcessingRefresh] = []
        for index in inputs.indices {
            guard var settings = inputs[index].dataSettings, settings.takesLogbookProcessing,
                let session = settings.settingsSessionID, let now = inForce(session)
            else { continue }
            let before = settings.processing
            settings.takeProcessing(now)
            let parts = settings.processing.differences(from: before)
            guard !parts.isEmpty else { continue }
            inputs[index].changeDataSettings { $0 = settings }
            changes.append(ProcessingRefresh(input: inputs[index].id, parts: parts))
        }
        return changes
    }

    /// Lets a data file follow its session from here on, with `processing` its copy. What the video had set for the
    /// file goes: Undo brings it back.
    public mutating func useLogbookProcessing(_ id: InputID, copy processing: DataProcessing) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].changeDataSettings { $0.followProcessing(processing) }
    }

    /// Gives a data file settings of its own, beginning with those it is read with now. Its positions are then worked
    /// on with the rest, as every video's own settings do.
    public mutating func useOwnProcessing(_ id: InputID) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].changeDataSettings { ($0.followsLogbookProcessing, $0.processingDetached) = (false, false) }
    }
}

extension Input {
    /// What the file now chosen for this input means for how its data is worked on, which is never another for it:
    /// another file than the session's keeps the copy it has and follows no more, and the session's own again follows
    /// where that changes nothing. Returns whether it stopped.
    public mutating func relinkProcessing(_ match: FileContents.Match, inForce: DataProcessing?) -> Bool {
        guard let settings = dataSettings, settings.followsLogbookProcessing else { return false }
        switch match {
        case .other:
            changeDataSettings { $0.processingDetached = true }
            return !settings.processingDetached
        case .session where settings.processingDetached:
            var following = settings
            guard let inForce else { return false }
            following.followProcessing(inForce)
            if following.processing == settings.processing { changeDataSettings { $0 = following } }
            return false
        case .session, .asBefore: return false
        }
    }
}

/// Where the settings of a data file are from, as its inspector's pop-up says it (#935).
public enum ProcessingSource: Hashable, Sendable {
    /// The session's in the Logbook, as they are there now.
    case logbook
    /// The last the video had from there: the file was relinked to another, or this Logbook does not have the session.
    case kept
    case own

    /// `isInLogbook`: whether the Logbook has the session the file is.
    public init(_ settings: DataInputSettings, isInLogbook: Bool) {
        self =
            !settings.followsLogbookProcessing
            ? .own : settings.takesLogbookProcessing && isInLogbook ? .logbook : .kept
    }

    /// What the pop-up offers of a file that is `self`; empty for a file that could have no other than its own.
    /// `canFollow`: the file is that of a session of the Logbook's.
    public func choices(canFollow: Bool) -> [ProcessingSource] {
        switch self {
        case .logbook: [.logbook, .own]
        case .kept: (canFollow ? [.logbook] : []) + [.kept, .own]
        case .own: canFollow ? [.logbook, .own] : []
        }
    }

    public var title: String {
        switch self {
        case .logbook: "As in the Logbook"
        case .kept: "As Last in the Logbook"
        case .own: "This Video’s Own"
        }
    }
}

/// What a video says of the settings its data follows.
public enum ProcessingWording {
    static func names(_ parts: [ProcessingPart]) -> String {
        parts.map { part in
            switch part {
            case .setting(let setting): setting.title
            case .fields: "Calculated Fields"
            }
        }
        .formatted(.list(type: .and).locale(Locale(identifier: "en")))
    }

    /// The Logbook's settings are not what the video had, and the video has taken them.
    public static func followed(_ changes: [ProcessingRefresh]) -> String {
        var parts: [ProcessingPart] = []
        for part in changes.flatMap(\.parts) where !parts.contains(part) { parts.append(part) }
        return "This video followed the Logbook’s processing, which has changed for \(names(parts))."
    }

    public static func follows(_ file: String, session: String) -> String {
        "“\(file)” is worked on as its session is in the Logbook now: \(session)."
    }

    /// Of a file that is another than its session's now.
    public static func stopped(_ file: String) -> String {
        "“\(file)” is another file now and no longer follows the Logbook’s processing. It keeps the settings it had."
    }

    /// The same, after a sentence that says it is another file for its mapping or its laps.
    public static let stoppedToo = "Its processing stays as it was too, and is changed in the inspector."

    /// The driver gave it settings of its own.
    public static func isOwn(_ file: String, _ settings: DataInputSettings) -> String {
        "“\(file)” has its own processing in this video now." + (settings.worksOnSamples ? " \(positionsMove)" : "")
    }

    /// Under the pop-up of a file that follows, while what the Logbook's cars say is not known.
    public static let unreadable =
        "The Logbook’s cars could not be read, so the video keeps the settings it last had from there."

    /// In the Attributes window, of which videos a change there reaches.
    public static let whichVideosFollow =
        "A video follows too where its data file says As in the Logbook in the inspector. One that says This Video’s "
        + "Own keeps its settings, as the videos saved by an earlier version do."

    /// What the pop-up is for.
    public static let help =
        "Whether this file is worked on as its session is in the Logbook, or in a way of this video’s own"

    /// Under the pop-up: where the settings come from, and what that means for the map and the lap times once
    /// anything is smoothed or resampled.
    public static func explanation(_ source: ProcessingSource, _ settings: DataInputSettings) -> String {
        let works = settings.worksOnSamples
        switch source {
        case .logbook:
            return "Set for the session, its car or all sessions in the Logbook, and followed from there."
                + (works ? " \(positionsStay)" : "")
        case .kept:
            let why =
                settings.processingDetached
                ? "This file does not follow the Logbook since it was relinked."
                : "This file’s session is not in this Logbook."
            return "\(why) The video keeps the settings it last had from there." + (works ? " \(positionsStay)" : "")
        case .own:
            return "Set here, for this video alone." + (works ? " \(positionsMove)" : "")
        }
    }

    static let positionsStay =
        "Smoothing and resampling leave the positions as recorded here, so they move neither the map’s line nor the "
        + "lap times. With This Video’s Own the same settings reach the positions too, and both can change."
    static let positionsMove =
        "Smoothing and resampling reach the positions too, so the map’s line and the lap times can differ from those "
        + "of the positions as recorded, which the Logbook has."
}
