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

    /// The part of `range` that has a picture, cut as at a recording's ends: up to the stretch when it begins before it,
    /// else from its end on. `nil` when there is none.
    public func pictured(of range: ClosedRange<Double>) -> ClosedRange<Double>? {
        if range.lowerBound < start { return range.lowerBound...min(range.upperBound, start) }
        let from = max(range.lowerBound, end)
        return from < range.upperBound ? from...range.upperBound : nil
    }

    /// "GX020001.MP4 and GX040001.MP4".
    public static func words(_ names: [String]) -> String {
        names.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
    }
}
