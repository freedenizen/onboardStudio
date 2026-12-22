import Foundation
import TelemetryKit

/// How a service keeps its photos as tiles (#942): squares of 256 pixels in Web Mercator, the way every web
/// map is cut, each at an address of its own that says how far in and which one.
public struct AerialPhotoTiles: Equatable, Sendable {
    public enum Order: Equatable, Sendable {
        /// `{z}/{x}/{y}`.
        case columnFirst
        /// `{z}/{y}/{x}`, as a WMTS has it.
        case rowFirst
    }

    let order: Order
    /// What the address ends in, after a dot.
    let ending: String
    /// How far in there are tiles.
    public let zooms: ClosedRange<Int>

    /// Pixels a side.
    public static let side = 256
}

/// The tiles that cover a box, and where on them a place is.
public struct AerialPhotoTileGrid: Equatable, Sendable {
    public struct Tile: Equatable, Sendable {
        /// From the 180th meridian, and from the north.
        public var column: Int
        public var row: Int
        /// Where it lies, and where it goes in the picture of all of them.
        public var piece: AerialPhotoLookup.Piece
    }

    public let zoom: Int
    /// Row after row from the north-west.
    public let tiles: [Tile]
    /// The size of all of them together, in pixels.
    public let width: Int
    public let height: Int
    /// The size of the picture of the box to make of them, in pixels: that of any source's, but where the tiles are
    /// too coarse for that, no more than the pixels they have.
    public let pictureWidth: Int
    public let pictureHeight: Int
    private let firstColumn: Int
    private let firstRow: Int

    /// Those of `tiles` that `box` is on, at the zoom whose pixels are nearest in size to those of the picture of
    /// it (`AerialPhotoLookup.pixelSize`): 0.6 m, or more for a circuit too large for that. Where the service
    /// goes no further in than something coarser, that is what there is, and no further in than `finest` when that
    /// is given.
    public init(covering box: GeoBox, of tiles: AerialPhotoTiles, finest: Int? = nil) {
        let size = AerialPhotoLookup.pixelSize(of: box)
        // Degrees of latitude in a pixel, of the picture and of a tile in the middle of the box.
        let wanted = max((box.north - box.south) / Double(size.height), (box.east - box.west) / Double(size.width))
        let shrink = cos(box.centre.latitude * .pi / 180)
        func pixel(_ zoom: Int) -> Double { 360 * shrink / Self.side(at: zoom) }
        let zooms = tiles.zooms.lowerBound...max(min(finest ?? .max, tiles.zooms.upperBound), tiles.zooms.lowerBound)
        zoom = zooms.min { abs(pixel($0) - wanted) < abs(pixel($1) - wanted) } ?? zooms.upperBound
        // The nearest of all zooms is at most a third larger than wanted, which is spread over the usual pixels.
        let ratio = pixel(zoom) / wanted
        let coarseness = ratio > 1.4 ? ratio : 1
        pictureWidth = max(Int((Double(size.width) / coarseness).rounded()), 1)
        pictureHeight = max(Int((Double(size.height) / coarseness).rounded()), 1)

        let across = Self.side(at: zoom)
        let last = (1 << zoom) - 1
        /// A side of the box that is the side of a tile does not take in the next one.
        func range(_ from: Double, _ to: Double) -> ClosedRange<Int> {
            let side = Double(AerialPhotoTiles.side)
            let first = min(max(Int((from / side).rounded(.down)), 0), last)
            return first...min(max(Int((to / side).rounded(.up)) - 1, first), last)
        }
        let columns = range(
            Self.across(box.west) * across, Self.across(box.east) * across)
        let rows = range(Self.down(box.north) * across, Self.down(box.south) * across)
        firstColumn = columns.lowerBound
        firstRow = rows.lowerBound
        width = columns.count * AerialPhotoTiles.side
        height = rows.count * AerialPhotoTiles.side
        let count = Double(1 << zoom)
        self.tiles = rows.flatMap { row in
            columns.compactMap { column in
                GeoBox(
                    west: Double(column) / count * 360 - 180, south: Self.latitude(down: Double(row + 1) / count),
                    east: Double(column + 1) / count * 360 - 180, north: Self.latitude(down: Double(row) / count)
                ).map { place in
                    Tile(
                        column: column, row: row,
                        piece: .init(
                            box: place, x: (column - columns.lowerBound) * AerialPhotoTiles.side,
                            y: (row - rows.lowerBound) * AerialPhotoTiles.side, width: AerialPhotoTiles.side,
                            height: AerialPhotoTiles.side))
                }
            }
        }
    }

    /// How far a meridian is from the left of the picture of all the tiles, in pixels.
    public func x(of longitude: Double) -> Double {
        Self.across(longitude) * Self.side(at: zoom) - Double(firstColumn * AerialPhotoTiles.side)
    }

    /// How far a parallel is from the top of it, in pixels. They are further apart the further from the equator.
    public func y(of latitude: Double) -> Double {
        Self.down(latitude) * Self.side(at: zoom) - Double(firstRow * AerialPhotoTiles.side)
    }

    // MARK: - Web Mercator

    /// The whole world's side in pixels.
    private static func side(at zoom: Int) -> Double { Double(AerialPhotoTiles.side) * Double(1 << zoom) }

    /// From 0 at the 180th meridian to 1 there again.
    private static func across(_ longitude: Double) -> Double { (longitude + 180) / 360 }

    /// From 0 at 85° north to 1 at 85° south.
    private static func down(_ latitude: Double) -> Double {
        (1 - asinh(tan(latitude * .pi / 180)) / .pi) / 2
    }

    private static func latitude(down: Double) -> Double { atan(sinh((1 - 2 * down) * .pi)) * 180 / .pi }
}
