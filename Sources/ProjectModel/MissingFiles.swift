import Foundation

/// The later files of a recording that cannot be found, and the stretch of it they leave without a picture (#1086), in
/// the recording's own seconds. What is before it is counted from the recording's start and what is after it from its
/// end, so where more than one file is missing, one that is there between them has no place that is known: the stretch
/// goes over it too.
public struct MissingFiles: Hashable, Sendable {
    /// The missing files, by name.
    public let names: [String]
    public let start: Double
    /// The first moment after it; infinite when nothing says where that is.
    public let end: Double

    public init(names: [String], start: Double, end: Double = .infinity) {
        (self.names, self.start, self.end) = (names, start, end)
    }

    public func contains(_ seconds: Double) -> Bool { seconds >= start && seconds < end }

    /// The shortest part left by the cut that is shown: three frames at 30 a second. Anything shorter is a flash nobody
    /// can make out, and one that begins and ends at the same tick of the player's clock never comes to its end, so it
    /// would play on into the next file.
    public static let shortestPart = 0.1

    /// The part of `range` that has a picture, cut as at a recording's ends: up to the stretch when it begins before it,
    /// else from its end on. `nil` when there is none, or too little of it to show.
    public func pictured(of range: ClosedRange<Double>) -> ClosedRange<Double>? {
        let (from, to) = (range.lowerBound, range.upperBound)
        if (from < start && to <= start) || from >= end { return range }
        if start - from >= Self.shortestPart { return from...start }
        return to - end >= Self.shortestPart ? end...to : nil
    }

    /// "GX020001.MP4 and GX040001.MP4".
    public static func words(_ names: [String]) -> String {
        names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
    }
}
