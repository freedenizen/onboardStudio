import Foundation

/// Lining a file up without being asked (#936): the driver said whose file it is, not by what to place it, and may
/// have picked another session's. So it is held to more than a match the driver chose a channel for.
extension DataAlignment {
    /// What a match has to be for nobody to be asked about it, beside `Result.isConfident`.
    public struct UnaskedTest: Sendable, Equatable {
        /// The least correlation. The same revs recorded twice agree almost wholly, and so do a speed from
        /// the GPS and one from the wheels. Those of another session at the same circuit, laid lap over lap, agree well
        /// enough to pass `Result.isConfident`, but never that well.
        public var score: Double
        /// The least share of the shorter recording that both must have at the match. Two loggers of one drive were
        /// both on for most of the shorter one, and a short stretch at the edge of two drives can agree by luck.
        public var share: Double

        public init(score: Double = 0.97, share: Double = 0.5) {
            self.score = score
            self.share = share
        }
    }

    /// The channel of `roles`, which are most telling first, that a file is placed by unasked: the first that means
    /// the same in any logger. `nil` when there is none, whatever else the two share: a temperature that warms up
    /// alike in both says too little. Only the first is tried, as one that disagrees is a reason to ask and not to
    /// look for another that agrees.
    public static func unaskedRole(among roles: [ChannelRole]) -> ChannelRole? {
        roles.first { preferredRoles.contains($0) }
    }

    /// Where `other` fits against `reference` by `role`, over at least the share of the shorter one `test` asks for;
    /// `nil` as for `align(_:to:by:)`.
    public static func alignUnasked(
        _ other: TelemetrySession, to reference: TelemetrySession, by role: ChannelRole, test: UnaskedTest = .init()
    ) -> Result? {
        let spans = [other[role], reference[role]].map { channel -> Double in
            guard let first = channel?.firstTime, let last = channel?.lastTime else { return 0 }
            return last - first
        }
        let shared = max(defaultMinimumOverlap, (spans.min() ?? 0) * test.share)
        return align(other, to: reference, by: role, minimumOverlap: shared)
    }
}

extension DataAlignment.Result {
    /// Whether the match can be kept without asking.
    public func passes(_ test: DataAlignment.UnaskedTest = .init()) -> Bool { isConfident && score >= test.score }
}
