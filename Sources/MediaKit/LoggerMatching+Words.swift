import Foundation
import ProjectModel
import TelemetryKit

extension LoggerMatching.Outcome {
    /// Why the file was not lined up, in a sentence; `nil` when it was.
    public var reason: String? {
        func title(_ role: String) -> String { ChannelRole.pickerTitle(forIdentifier: role) }
        func seconds(_ value: Double, _ places: Int) -> String { String(format: "%.\(places)f s", value) }
        return switch self {
        case .linedUp: nil
        case .nothingShared:
            "It has no channel in common with this session’s own file that changes enough to line them up by."
        case .notTried: "Choose a channel that both files recorded to line it up by."
        case .noClearMatch(let role, let score):
            "No match by \(title(role)) is clear enough"
                + (score.map { " (best \(String(format: "%.2f", $0)))." } ?? ".")
        case .tooLittle(let role, let shared, let needed):
            "The files share only \(seconds(shared, 1)) of \(title(role)), and a match needs \(seconds(needed, 0))."
        case .sessionNotRead: "This session’s own file could not be read."
        case .loggerNotFound: "The file is not where the Logbook last saw it."
        case .loggerNotRead: "The file could not be read."
        }
    }
}

extension LogbookEntry.SourceFile {
    /// What a session says of another logger's file kept with it: how it is lined up and so whether it is read, and
    /// what came of the last try, `outcome`, when that changed nothing.
    public func lineUpWords(after outcome: LoggerMatching.Outcome? = nil) -> String {
        let read = "The channels only it has are read with this session."
        let words =
            switch lineUp?.origin {
            case .match(let role, let score):
                "Lined up by \(ChannelRole.pickerTitle(forIdentifier: role)) "
                    + "(match \(String(format: "%.2f", score))). \(read)"
            case .byHand: "Lined up by hand. \(read)"
            case nil: "Not lined up, so nothing is read from it."
            }
        return [words, outcome?.reason].compactMap(\.self).joined(separator: " ")
    }
}
