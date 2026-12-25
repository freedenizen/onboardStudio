import Foundation

/// How this data file's laps are divided into sectors.
///
/// Sector geometry cannot be fetched — no open source publishes it under a usable licence and no
/// logger format surveyed carries it (`docs/tracks-and-sectors.md`) — so it is derived from the
/// driving or drawn here.
public struct SectorSpec: Hashable, Codable, Sendable {
    public enum Mode: String, Hashable, Codable, Sendable, CaseIterable {
        /// Equal parts of the reference lap's distance.
        case equalDistance
        /// Equal parts, with each boundary moved onto the nearest straight.
        case cornerAware
        /// The gate lines in `lines`.
        case manual

        public var displayName: String {
            switch self {
            case .equalDistance: "Equal distances"
            case .cornerAware: "On the straights"
            case .manual: "Gates I place"
            }
        }
    }

    public var mode: Mode
    /// Sectors per lap for `equalDistance` and `cornerAware`. Three is the convention.
    public var count: Int
    /// Gate lines for `manual`, in the order the track runs them.
    public var lines: [LapLineSpec]

    public init(mode: Mode = .equalDistance, count: Int = 3, lines: [LapLineSpec] = []) {
        self.mode = mode
        self.count = count
        self.lines = lines
    }

    private enum CodingKeys: String, CodingKey { case mode, count, lines }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? .equalDistance
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 3
        lines = try c.decodeIfPresent([LapLineSpec].self, forKey: .lines) ?? []
    }
}
