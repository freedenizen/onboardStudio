import Foundation

/// Where a circuit's tarmac ends, left and right of the way it is driven (#918).
///
/// The edges are places in the world and not offsets from anybody's lap, so they mean the same for
/// every session and every driver, and a file that carries them can be handed on.
///
/// Each side is a loop of points in driving order: the last point leads on to the first. Two points
/// next to each other and further apart than `longestStep` have a gap between them, where the edge
/// is not known. The sides need not have the same number of points, nor begin at the same place; one
/// that is not known at all is empty.
public struct TrackEdges: Hashable, Sendable {
    /// Where the edges came from.
    public struct Source: Hashable, Codable, Sendable {
        public var kind: Kind
        /// Which picture, in the words its licence asks for, or whose laps: "USGS NAIP, 2022".
        public var detail: String?

        public init(kind: Kind, detail: String? = nil) {
            self.kind = kind
            self.detail = detail
        }
    }

    public enum Side: String, Hashable, Codable, Sendable { case left, right }

    /// Points of one side, first to last and both included, that the measuring was not sure of. As
    /// the side is a loop, `last` may be before `first`.
    public struct Stretch: Hashable, Codable, Sendable {
        public var side: Side
        public var first: Int
        public var last: Int

        public init(side: Side, first: Int, last: Int) {
            self.side = side
            self.first = first
            self.last = last
        }
    }

    /// Metres between neighbouring points beyond which the edge between them is not known.
    public static let longestStep = 50.0
    /// The most points a side may have: a point every half metre of the longest circuit there is.
    /// More is a damaged file.
    public static let maximumPoints = 50_000

    public var left: [GeoPoint]
    public var right: [GeoPoint]
    public var source: Source
    public var uncertain: [Stretch]
    public var adjustedByHand: Bool
    public var measured: Date

    public init(
        left: [GeoPoint], right: [GeoPoint], source: Source, uncertain: [Stretch] = [], adjustedByHand: Bool = false,
        measured: Date = Date()
    ) {
        self.left = left
        self.right = right
        self.source = source
        self.uncertain = uncertain
        self.adjustedByHand = adjustedByHand
        self.measured = measured
    }

    /// The edges as a file keeps them, their coordinates rounded to a centimetre; `nil` for ones that
    /// cannot be a circuit's: a side with a single point or more than `maximumPoints`, or a coordinate
    /// that is not a place. One side may be empty, when only the other is known. An uncertain stretch of
    /// points that are not there is left out.
    public func sanitised() -> TrackEdges? {
        guard !left.isEmpty || !right.isEmpty else { return nil }
        for side in [left, right] where !side.isEmpty {
            guard (2...Self.maximumPoints).contains(side.count), side.allSatisfy(Self.isPlace) else { return nil }
        }
        var sound = self
        sound.left = left.map(Self.rounded)
        sound.right = right.map(Self.rounded)
        sound.uncertain = uncertain.filter { stretch in
            let points = stretch.side == .left ? left.indices : right.indices
            return points.contains(stretch.first) && points.contains(stretch.last)
        }
        return sound
    }

    /// Whether the edges are in the same places as `other`'s, to the centimetre a file keeps, and doubted at
    /// the same ones. The library's file and a project's do not keep the time they were measured alike.
    public func isSamePlaces(as other: TrackEdges) -> Bool {
        if left == other.left, right == other.right, uncertain == other.uncertain { return true }
        guard left.count == other.left.count, right.count == other.right.count else { return false }
        guard let mine = sanitised(), let theirs = other.sanitised() else { return false }
        return mine.left == theirs.left && mine.right == theirs.right && mine.uncertain == theirs.uncertain
    }

    private static func isPlace(_ point: GeoPoint) -> Bool {
        // A NaN is in no range.
        (-90.0...90).contains(point.latitude) && (-180.0...180).contains(point.longitude)
    }

    /// To 7 decimal places of a degree, about a centimetre.
    private static func rounded(_ point: GeoPoint) -> GeoPoint {
        GeoPoint(latitude: (point.latitude * 1e7).rounded() / 1e7, longitude: (point.longitude * 1e7).rounded() / 1e7)
    }
}

extension TrackEdges.Source {
    /// How they were found. A word a later build adds is kept as it is, so a file read and
    /// written by this one does not lose it.
    public struct Kind: RawRepresentable, Hashable, Codable, Sendable {
        public var rawValue: String

        public init(rawValue: String) { self.rawValue = rawValue }

        /// Measured on a picture taken from above.
        public static let aerialPhoto = Kind(rawValue: "aerialPhoto")
        /// Laps driven along the edges.
        public static let edgeLaps = Kind(rawValue: "edgeLaps")
        /// Drawn by hand.
        public static let drawn = Kind(rawValue: "drawn")
    }
}

extension TrackEdges: Codable {
    private enum CodingKeys: String, CodingKey { case left, right, source, uncertain, adjustedByHand, measured }

    /// Throws for edges that are not sound (`sanitised`); what only describes them is read as far as
    /// it can be, since a file comes from other people and from later builds.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func points(_ key: CodingKeys) throws -> [GeoPoint] {
            // Counted before it is read, so that a file of millions costs nothing.
            let count = try c.nestedUnkeyedContainer(forKey: key).count ?? 0
            guard count <= Self.maximumPoints else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "\(count) points")
            }
            return try c.decode([GeoPoint].self, forKey: key)
        }
        let read = TrackEdges(
            left: try points(.left), right: try points(.right),
            source: (try? c.decode(Source.self, forKey: .source)) ?? Source(kind: .init(rawValue: "unknown")),
            uncertain: (try? c.decode([Stretch].self, forKey: .uncertain)) ?? [],
            adjustedByHand: (try? c.decode(Bool.self, forKey: .adjustedByHand)) ?? false,
            measured: (try? c.decode(Date.self, forKey: .measured)) ?? Date(timeIntervalSince1970: 0))
        guard let sound = read.sanitised() else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Not the edges of a circuit"))
        }
        self = sound
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(left.map(Self.rounded), forKey: .left)
        try c.encode(right.map(Self.rounded), forKey: .right)
        try c.encode(source, forKey: .source)
        if !uncertain.isEmpty { try c.encode(uncertain, forKey: .uncertain) }
        try c.encode(adjustedByHand, forKey: .adjustedByHand)
        try c.encode(measured, forKey: .measured)
    }
}
