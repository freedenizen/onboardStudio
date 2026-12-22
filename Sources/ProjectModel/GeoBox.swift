import Foundation
import TelemetryKit

/// A rectangle of the Earth's surface in degrees, north up and not across the 180th meridian: what a
/// picture of the ground covers, or the space some laps took (#918).
public struct GeoBox: Hashable, Codable, Sendable {
    public var west: Double
    public var south: Double
    public var east: Double
    public var north: Double

    /// Metres in a degree north and in a degree east at the equator, as the replay's plane and the
    /// lap matcher have them.
    static let metersPerDegreeLatitude = 110_540.0
    static let metersPerDegreeAtEquator = 111_320.0

    /// `nil` for anything that is not a rectangle with an area on the Earth.
    public init?(west: Double, south: Double, east: Double, north: Double) {
        guard [west, south, east, north].allSatisfy(\.isFinite), west < east, south < north, west >= -180, east <= 180,
            south >= -90, north <= 90
        else { return nil }
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard
            let box = GeoBox(
                west: try container.decode(Double.self, forKey: .west),
                south: try container.decode(Double.self, forKey: .south),
                east: try container.decode(Double.self, forKey: .east),
                north: try container.decode(Double.self, forKey: .north))
        else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Not a rectangle on the Earth"))
        }
        self = box
    }

    public var centre: GeoPoint { GeoPoint(latitude: (south + north) / 2, longitude: (west + east) / 2) }
    public var widthMeters: Double { (east - west) * metersPerDegreeLongitude }
    public var heightMeters: Double { (north - south) * Self.metersPerDegreeLatitude }

    private var metersPerDegreeLongitude: Double {
        // Never quite nothing, so a box at a pole still has a width to divide by.
        Self.metersPerDegreeAtEquator * max(cos(centre.latitude * .pi / 180), 0.01)
    }

    public func contains(_ other: GeoBox) -> Bool {
        west <= other.west && south <= other.south && east >= other.east && north >= other.north
    }

    public func union(_ other: GeoBox) -> GeoBox {
        var box = self
        box.west = min(west, other.west)
        box.south = min(south, other.south)
        box.east = max(east, other.east)
        box.north = max(north, other.north)
        return box
    }

    /// Grown by `meters` on every side, held on the Earth; `nil` when a negative figure leaves nothing.
    public func grown(by meters: Double) -> GeoBox? {
        let up = meters / Self.metersPerDegreeLatitude
        let across = meters / metersPerDegreeLongitude
        return GeoBox(
            west: max(west - across, -180), south: max(south - up, -90), east: min(east + across, 180),
            north: min(north + up, 90))
    }
}
