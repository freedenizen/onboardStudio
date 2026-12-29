import Foundation
import ProjectModel
import TelemetryKit

/// A session's own file and another logger's, both read as the Logbook reads them, to be lined up (#936).
public struct LoggerMatching: Sendable {
    /// What came of lining up, or why nothing did.
    public enum Outcome: Hashable, Sendable {
        case linedUp(LoggerLineUp)
        /// The two have no channel in common that could place one against the other.
        case nothingShared
        /// Not tried unasked: what they share says too little for that.
        case notTried
        /// The best placement by the channel is not good enough; `nil` when none agrees at all.
        case noClearMatch(role: String, score: Double?)
        /// The files share too few seconds of the channel.
        case tooLittle(role: String, shared: Double, needed: Double)
        case sessionNotRead
        case loggerNotFound
        case loggerNotRead

        public var lineUp: LoggerLineUp? { if case .linedUp(let lineUp) = self { lineUp } else { nil } }
    }

    public let session: TelemetrySession
    public let logger: TelemetrySession
    /// The channels both recorded that the driver can line them up by, most telling first.
    public let roles: [ChannelRole]

    /// `session` may have been read with its lined-up loggers: a channel only one of those has is not the session's own,
    /// and lines nothing up, this logger's own included.
    public init(session: TelemetrySession, logger: TelemetrySession) {
        self.session = session
        self.logger = logger
        roles = DataAlignment.sharedRoles(session, logger).filter { !session.joinedRoles.contains($0) }
    }

    public enum Read: Sendable {
        case read(LoggerMatching)
        case notRead(Outcome)
    }

    /// `session`, `nil` when its file could not be read, and the logger's `file` read as it is.
    public static func read(
        _ file: LogbookEntry.SourceFile, with session: TelemetrySession?, as reading: SessionReading
    ) -> Read {
        guard let session else { return .notRead(.sessionNotRead) }
        return switch LogbookReferences.logger(file, as: reading) {
        case .notFound: .notRead(.loggerNotFound)
        case .notRead: .notRead(.loggerNotRead)
        case .read(let logger): .read(LoggerMatching(session: session, logger: logger))
        }
    }

    /// Lined up by the channel the driver chose.
    public func by(_ role: ChannelRole) -> Outcome {
        outcome(of: DataAlignment.align(logger, to: session, by: role), by: role) { $0.isConfident }
    }

    /// Lined up as the file is added, which only a match nobody would doubt does.
    public func unasked(_ test: DataAlignment.UnaskedTest = .init()) -> Outcome {
        guard !roles.isEmpty else { return .nothingShared }
        guard let role = DataAlignment.unaskedRole(among: roles) else { return .notTried }
        return outcome(of: DataAlignment.alignUnasked(logger, to: session, by: role, test: test), by: role) {
            $0.passes(test)
        }
    }

    private func outcome(
        of result: DataAlignment.Result?, by role: ChannelRole, isGoodEnough: (DataAlignment.Result) -> Bool
    ) -> Outcome {
        let name = role.identifier
        guard let result else {
            let spans = [session[role], logger[role]].map { channel -> Double in
                guard let first = channel?.firstTime, let last = channel?.lastTime else { return 0 }
                return last - first
            }
            let (shared, needed) = (spans.min() ?? 0, DataAlignment.defaultMinimumOverlap)
            return shared < needed
                ? .tooLittle(role: name, shared: shared, needed: needed) : .noClearMatch(role: name, score: nil)
        }
        guard result.hasEnoughOverlap else {
            return .tooLittle(role: name, shared: max(0, result.overlap), needed: result.minimumOverlap)
        }
        guard isGoodEnough(result), let lineUp = LoggerLineUp(result) else {
            return .noClearMatch(role: name, score: result.score)
        }
        return .linedUp(lineUp)
    }
}

extension LogbookReferences {
    /// The file of another logger as the session it is kept with is read, `reading`: what it is lined up by, and what
    /// its channels are taken from.
    public static func logger(_ file: LogbookEntry.SourceFile, as reading: SessionReading) -> LoggerRead {
        guard let url = file.resolve() else { return .notFound }
        var settings = settings(of: reading)
        settings.importerID = file.importerID
        // Worked out once, on the session with every channel there is.
        settings.calculatedFields = []
        return (try? ProjectCompiler.importOtherLogger(at: url, settings: settings)).map { .read($0) } ?? .notRead
    }

    public enum LoggerRead: Sendable {
        case read(TelemetrySession)
        case notFound
        case notRead
    }

    /// How the loggers of a session read as `reading` are read: as its own file is, but for what times its laps.
    static func settings(of reading: SessionReading) -> DataInputSettings {
        var settings = DataInputSettings(attributeMappings: reading.mapping)
        settings.takeProcessing(reading.processing)
        settings.positionsAsRecorded = true
        return settings
    }
}
