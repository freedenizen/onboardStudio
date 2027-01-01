import Foundation
import TelemetryKit

/// The file of a session's other logger in a video (#936). In the Logbook it is read with the session once the two are
/// lined up; in a video it is a data file of its own, whose place beside the session's own file is then the Logbook's.
extension DataInputSettings {
    /// The Logbook session whose attribute mapping and processing reach the file: the one it is, or the one it is
    /// another logger of, as a session's mapping is for all its files.
    public var settingsSessionID: UUID? { logbookEntryID ?? joinedLogbookEntryID }

    /// Whether it is another logger's file of a session, and not a session's own.
    public var isOtherLogger: Bool { logbookEntryID == nil && joinedLogbookEntryID != nil }

    /// Whether it is read as the Logbook reads another logger's: a row of the session's mapping that names a column of
    /// the first file says nothing of this one. Not with a mapping of the video's own, which is about this file.
    public var readsAsOtherLogger: Bool { isOtherLogger && logbookMapping != nil }
}

/// A logger's file whose place beside its session's own file moved: what it shows comes later when positive.
public struct LoggerMove: Hashable, Sendable {
    public var input: InputID
    /// `nil` for one that had no line-up of the Logbook's before.
    public var seconds: Double?

    public init(input: InputID, seconds: Double?) {
        self.input = input
        self.seconds = seconds
    }
}

extension Project {
    /// The session's own file beside which the file of its other logger lies; `nil` when the video does not have it.
    public func ownFile(besideLogger id: InputID) -> Input? {
        guard let settings = input(id)?.dataSettings, settings.isOtherLogger else { return nil }
        return dataInputs.first { $0.dataSettings?.logbookEntryID == settings.joinedLogbookEntryID }
    }

    /// Whether where this file sits is the line-up of its session's loggers and nothing else, so that it has no place
    /// of its own to change here.
    public func takesLineUpFromLogbook(_ id: InputID) -> Bool {
        guard let settings = input(id)?.dataSettings, settings.followsLogbookLineUp, settings.logbookLineUp != nil
        else { return false }
        return ownFile(besideLogger: id) != nil
    }

    /// Puts every logger's file that follows its session's line-up where that has it, beside the session's own file
    /// wherever that is now. One that is there already is not touched.
    public mutating func seatLoggers() {
        for index in inputs.indices {
            guard let settings = inputs[index].dataSettings, settings.followsLogbookLineUp,
                let lineUp = settings.logbookLineUp, let own = ownFile(besideLogger: inputs[index].id)?.sync
            else { continue }
            // The two show the same moment, whose time in the logger's file is the session's less the offset.
            let place = SyncSettings(
                startPositionInInput: own.startPositionInInput - lineUp.offset, offsetInProject: own.offsetInProject,
                playSpeed: own.playSpeed)
            if !inputs[index].sync.isInStep(with: place) { inputs[index].sync = place }
        }
    }

    /// Takes the Logbook's line-up of every logger's file that follows it. `lineUp` gives `nil` for one that is not
    /// lined up there, or that this Logbook does not have: the file stays where it is, by the last there was.
    ///
    /// It is no step of Undo, as with the mapping (`followMappings(_:)`): the Logbook's own Undo takes it back.
    public mutating func followLoggers(_ lineUp: (Input) -> LoggerLineUp?) -> [LoggerMove] {
        var moves: [LoggerMove] = []
        for index in inputs.indices {
            guard let settings = inputs[index].dataSettings, settings.followsLogbookLineUp,
                ownFile(besideLogger: inputs[index].id) != nil, let now = lineUp(inputs[index]),
                now != settings.logbookLineUp
            else { continue }
            inputs[index].changeDataSettings { $0.logbookLineUp = now }
            let was = settings.logbookLineUp?.offset
            // By another channel, or by hand, to the same place: that is how it says it is lined up, and no move.
            if was.map({ abs(now.offset - $0) > SyncSettings.seatTolerance }) ?? true {
                moves.append(LoggerMove(input: inputs[index].id, seconds: was.map { now.offset - $0 }))
            }
        }
        seatLoggers()
        return moves
    }

    /// Lets a logger's file follow its session's line-up from here on, with `lineUp`, which is in force there, its
    /// copy; `nil` where it is not lined up yet. Where the video had it goes: Undo brings it back.
    public mutating func useLogbookLineUp(_ id: InputID, copy lineUp: LoggerLineUp?) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].changeDataSettings { ($0.followsLogbookLineUp, $0.logbookLineUp) = (true, lineUp) }
        seatLoggers()
    }

    /// Gives a logger's file a place of its own, beginning with the one it has.
    public mutating func useOwnLineUp(_ id: InputID) {
        guard let index = inputs.firstIndex(where: { $0.id == id }) else { return }
        inputs[index].useOwnLineUp()
    }
}

extension Input {
    mutating func useOwnLineUp() {
        changeDataSettings { ($0.followsLogbookLineUp, $0.logbookLineUp) = (false, nil) }
    }

    /// What the file now chosen for this input means for its line-up: another recording lies elsewhere beside the
    /// session, so it stays where it is and is the video's from here on. Returns whether it stopped following.
    public mutating func relinkLineUp(_ match: FileContents.Match) -> Bool {
        guard match == .other, dataSettings?.followsLogbookLineUp == true else { return false }
        useOwnLineUp()
        return true
    }

    /// The driver has put the file somewhere while there was no line-up to follow: that is where they want it, and one
    /// made in the Logbook later does not take it away.
    public mutating func keepPlaceByHand(since before: Input) {
        guard sync != before.sync, let settings = dataSettings, settings.followsLogbookLineUp,
            settings.logbookLineUp == nil
        else { return }
        useOwnLineUp()
    }
}

/// How the file of another logger is lined up, as a video's inspector says it. Whose the line-up is, is a
/// `ProcessingSource`, as for how the file is worked on.
public enum LoggerLineUpStanding: Hashable, Sendable {
    /// As its session has it in the Logbook now.
    case linedUp(LoggerLineUp)
    /// The session has no line-up for it; `last` is the one the video took from there before.
    case notLinedUp(last: LoggerLineUp?)
    /// This Logbook does not have the session, or not the file with it.
    case notInLogbook(last: LoggerLineUp?)
    case own

    /// `isInLogbook`: whether the Logbook has the file with the session, `lineUp` how it is lined up there.
    public init(_ settings: DataInputSettings, isInLogbook: Bool, lineUp: LoggerLineUp?) {
        let last = settings.logbookLineUp
        self =
            if !settings.followsLogbookLineUp {
                .own
            } else if !isInLogbook {
                .notInLogbook(last: last)
            } else {
                lineUp.map(Self.linedUp) ?? .notLinedUp(last: last)
            }
    }

    public var source: ProcessingSource {
        switch self {
        case .linedUp, .notLinedUp: .logbook
        case .notInLogbook: .kept
        case .own: .own
        }
    }
}

/// What a video says of the line-up its loggers' files follow.
public enum LoggerFollowingWording {
    public static let undoFollow = "Use the Logbook’s Line-Up"
    public static let undoOwn = "Use This Video’s Own Line-Up"

    static func how(_ lineUp: LoggerLineUp) -> String {
        switch lineUp.origin {
        case .match(let role, let score):
            "by \(ChannelRole.pickerTitle(forIdentifier: role)) (match \(String(format: "%.2f", score)))"
        case .byHand: "by hand"
        }
    }

    /// Under the pop-up. `first` is the session's own file, as the video names it.
    public static func words(_ standing: LoggerLineUpStanding, first: String) -> String {
        switch standing {
        case .linedUp(let lineUp): "Lined up with “\(first)” \(how(lineUp)) in the Logbook, and moves with it."
        case .notLinedUp(.some):
            "Its session no longer has it lined up. It stays beside “\(first)” as it last was."
        case .notLinedUp(nil):
            "Its session does not have it lined up yet. Until it does, the file is where this video puts it."
        case .notInLogbook(let last?):
            "This Logbook does not have it with its session. It stays beside “\(first)” as it was lined up "
                + "\(how(last))."
        case .notInLogbook(nil):
            "This Logbook does not have it with its session, so the file is where this video puts it."
        case .own: "Where this video puts it. The Logbook’s line-up does not move it."
        }
    }

    public static func seconds(_ value: Double) -> String { String(format: "%.2f", abs(value)) + " s" }

    /// The Logbook's line-up is not what the video had, and the video has taken it. `label` names a file.
    public static func followed(_ moves: [LoggerMove], label: (InputID) -> String?) -> String? {
        let lines = moves.compactMap { move -> String? in
            guard let name = label(move.input) else { return nil }
            guard let seconds = move.seconds else { return "“\(name)” is lined up as its session is in the Logbook." }
            return "“\(name)” moved \(self.seconds(seconds)) \(seconds > 0 ? "later" : "earlier") with its session’s "
                + "line-up in the Logbook."
        }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    public static func follows(_ file: String, isLinedUp: Bool) -> String {
        isLinedUp
            ? "“\(file)” is lined up as its session is in the Logbook."
            : "“\(file)” follows its session’s line-up in the Logbook, which does not have it lined up yet."
    }

    public static func isOwn(_ file: String) -> String {
        "“\(file)” stays where it is, and has its own line-up in this video now."
    }

    public static func stopped(_ file: String) -> String {
        "“\(file)” is another file now and no longer follows the Logbook’s line-up. It stays where it was."
    }

    /// The same, after a sentence that says it is another file for something else.
    public static let stoppedToo = "It stays where it was, and no longer follows the Logbook’s line-up."

    /// Why **Line Up with** is dimmed for a file that follows.
    public static func linedUpThere(_ file: String) -> String {
        "\(file) is lined up in the Logbook. Choose This Video’s Own in its Synchronization to line it up here."
    }

    public static func missing(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let files = names.map { "“\($0)”" }.formatted(.list(type: .and).locale(Locale(identifier: "en")))
        return names.count == 1
            ? "The file of its other logger, \(files), was not found, so the video does not have it."
            : "The files of its other loggers, \(files), were not found, so the video does not have them."
    }

    public static let help =
        "Where this file lies beside the first: as its session has them lined up in the Logbook, or as this video says"
}

extension Project {
    /// The sessions of the Logbook its data files are of: each one's own, or the one it is another logger of.
    public var dataSessionIDs: Set<UUID> { Set(dataInputs.compactMap { $0.dataSettings?.settingsSessionID }) }
}
