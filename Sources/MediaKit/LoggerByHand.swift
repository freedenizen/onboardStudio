import Foundation
import ProjectModel
import TelemetryKit

/// Another logger's file being placed against its session's own by the driver (#936): the offset, and what there is to
/// see of it, a channel both files recorded with the one drawn over the other.
public struct LoggerByHand: Sendable {
    public let matching: LoggerMatching
    /// The names the two files go by in what is said.
    public let loggerName: String
    /// How the file was lined up before.
    public let before: LoggerLineUp?
    /// Seconds added to a time in the logger's file to reach the same moment in the session's own.
    public var offset: Double
    /// The channel drawn; `nil` when they share none.
    public var role: ChannelRole?
    /// How much of the session is drawn, in seconds; `nil` for all of it.
    public var shown: Double? { didSet { middle = middleInRange(middle) } }
    /// The moment in the middle of what is drawn.
    public private(set) var middle: Double

    /// Opens on the line-up there is, else with both files beginning together, on the channel that line-up was reached
    /// by, else the most telling one they share.
    public init(_ matching: LoggerMatching, loggerName: String, before: LoggerLineUp?) {
        self.matching = matching
        self.loggerName = loggerName
        self.before = before
        let whole = matching.session.timeRange ?? 0...0
        let start = matching.logger.timeRange?.lowerBound ?? 0
        offset = before?.offset ?? Self.rounded(whole.lowerBound - start)
        middle = (whole.lowerBound + whole.upperBound) / 2
        role = matching.roles.first
        if case .match(let identifier, _) = before?.origin, let role = ChannelRole(identifier: identifier),
            matching.roles.contains(role)
        {
            self.role = role
        }
    }

    // MARK: - The offset

    /// To the millisecond, which is all the field shows.
    private static func rounded(_ seconds: Double) -> Double { (seconds * 1_000).rounded() / 1_000 }

    public mutating func nudge(by seconds: Double) { offset = Self.rounded(offset + seconds) }

    /// The line-up to keep; `nil` when it is the one there was, which stays as it was reached.
    public var changed: LoggerLineUp? {
        if let before, before.offset == offset { return nil }
        return LoggerLineUp(offset: offset, origin: .byHand)
    }

    /// Where the logger's file lies in the session's time.
    private var loggerRange: ClosedRange<Double>? {
        matching.logger.timeRange.map { $0.lowerBound + offset...$0.upperBound + offset }
    }

    /// Whether any of the logger's file falls within the session. If none does nothing would be read from it.
    public var isWithinSession: Bool {
        guard offset.isFinite, let logger = loggerRange, let session = matching.session.timeRange else { return false }
        return logger.overlaps(session)
    }

    // MARK: - What is drawn

    /// The session's own time from end to end.
    public var whole: ClosedRange<Double> { matching.session.timeRange ?? 0...0 }

    /// The stretches worth offering, in seconds: those shorter than the session.
    public var stretches: [Double] {
        [300, 60, 10].filter { $0 < whole.upperBound - whole.lowerBound }
    }

    /// Where `middle` can be.
    public var middles: ClosedRange<Double> {
        let half = (shown ?? .infinity) / 2
        let centre = (whole.lowerBound + whole.upperBound) / 2
        guard whole.lowerBound + half < whole.upperBound - half else { return centre...centre }
        return whole.lowerBound + half...whole.upperBound - half
    }

    private func middleInRange(_ time: Double) -> Double { min(max(time, middles.lowerBound), middles.upperBound) }

    public mutating func look(at time: Double) { middle = middleInRange(time) }

    /// What is drawn, in the session's time.
    public var span: ClosedRange<Double> {
        guard let shown, shown < whole.upperBound - whole.lowerBound else { return whole }
        return middle - shown / 2...middle + shown / 2
    }

    /// The channel in the session's own file and in the logger's, each over its own readings from the lowest to the
    /// highest: the two may be of another scale, and it is the shape that has to agree.
    public func traces(columns: Int) -> (own: ChannelTrace, logger: ChannelTrace)? {
        guard let role, let own = matching.session[role], let other = matching.logger[role] else { return nil }
        return (
            ChannelTrace(own, over: span, columns: columns),
            ChannelTrace(other, offset: offset, over: span, columns: columns)
        )
    }

    // MARK: - In words

    /// Where the file begins and ends against the session.
    public var place: String {
        guard let logger = loggerRange, offset.isFinite, let session = matching.session.timeRange else {
            return "\(loggerName) has no times to line up."
        }
        if logger.lowerBound > session.upperBound {
            return "\(loggerName) begins after the session has ended, so nothing would be read from it."
        }
        if logger.upperBound < session.lowerBound {
            return "\(loggerName) ends before the session begins, so nothing would be read from it."
        }
        let begins = Self.against(logger.lowerBound - session.lowerBound)
        let ends = Self.against(logger.upperBound - session.upperBound)
        return "\(loggerName) begins \(begins) the session and ends \(ends) it."
    }

    private static func against(_ seconds: Double) -> String {
        guard abs(seconds) >= 0.005 else { return "with" }
        return String(format: "%.2f s ", abs(seconds)) + (seconds > 0 ? "after" : "before")
    }

    /// How well the channel agrees with the file where it is; `nil` with no channel.
    public var match: String? {
        guard let role,
            let agreement = DataAlignment.agreement(
                of: matching.logger, with: matching.session, by: role, offset: offset)
        else { return nil }
        let name = role.pickerTitle
        if agreement.overlap <= 0 { return "The files have no \(name) at the same moment here." }
        guard let score = agreement.score else {
            guard agreement.overlap < DataAlignment.defaultMinimumOverlap else {
                return "\(name) does not change here in one of the files, so there is nothing to match."
            }
            return "The files share \(String(format: "%.1f", agreement.overlap)) s of \(name) here, "
                + "too little to say how well it matches."
        }
        return "\(name) matches \(String(format: "%.2f", score)) here. 1 is a perfect match."
    }
}
