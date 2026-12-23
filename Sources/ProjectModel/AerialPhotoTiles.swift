import Foundation
import TelemetryKit

/// How a service keeps its photos as tiles (#942): squares in Web Mercator, the way every web map is cut, each at an
/// address of its own that says how far in and which one.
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
    /// How many pixels a side a tile may have, the likeliest first. More than one where it is not known until one has
    /// come: a tile of 512 pixels covers the same ground as one of 256 with the same address, twice as finely.
    public var sides = [256]
    /// What stands between a tile's numbers and the dot, to ask for the finer ones: "@2x".
    var mark = ""
    /// What the service answers for a tile it has not got: ground with no photo. Any other answer but a tile is the
    /// service not answering, which is never taken for there being no photo.
    public var missing: Set<Int> = [404]

    /// The same, with every tile `side` pixels a side.
    public func of(side: Int) -> AerialPhotoTiles {
        var tiles = self
        tiles.sides = [side]
        return tiles
    }

    /// How many pixels a side its tiles are taken to have.
    var side: Int { sides.first ?? 256 }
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
    /// A tile's side in pixels.
    private let side: Int

    /// Those of `tiles` that `box` is on, at the zoom whose pixels are nearest in size to those of the picture of
    /// it (`AerialPhotoLookup.pixelSize`): 0.6 m, or more for a circuit too large for that. Where the service
    /// goes no further in than something coarser, that is what there is, and no further in than `finest` when that
    /// is given.
    public init(covering box: GeoBox, of tiles: AerialPhotoTiles, finest: Int? = nil) {
        let size = AerialPhotoLookup.pixelSize(of: box)
        let side = tiles.side
        self.side = side
        // Degrees of latitude in a pixel, of the picture and of a tile in the middle of the box.
        let wanted = max((box.north - box.south) / Double(size.height), (box.east - box.west) / Double(size.width))
        let shrink = cos(box.centre.latitude * .pi / 180)
        func pixel(_ zoom: Int) -> Double { 360 * shrink / Self.world(side, at: zoom) }
        let zooms = tiles.zooms.lowerBound...max(min(finest ?? .max, tiles.zooms.upperBound), tiles.zooms.lowerBound)
        zoom = zooms.min { abs(pixel($0) - wanted) < abs(pixel($1) - wanted) } ?? zooms.upperBound
        // The nearest of all zooms is at most a third larger than wanted, which is spread over the usual pixels.
        let ratio = pixel(zoom) / wanted
        let coarseness = ratio > 1.4 ? ratio : 1
        pictureWidth = max(Int((Double(size.width) / coarseness).rounded()), 1)
        pictureHeight = max(Int((Double(size.height) / coarseness).rounded()), 1)

        let across = Self.world(side, at: zoom)
        let last = (1 << zoom) - 1
        /// An edge of the box that is the edge of a tile does not take in the next one.
        func range(_ from: Double, _ to: Double) -> ClosedRange<Int> {
            let first = min(max(Int((from / Double(side)).rounded(.down)), 0), last)
            return first...min(max(Int((to / Double(side)).rounded(.up)) - 1, first), last)
        }
        let columns = range(
            Self.across(box.west) * across, Self.across(box.east) * across)
        let rows = range(Self.down(box.north) * across, Self.down(box.south) * across)
        firstColumn = columns.lowerBound
        firstRow = rows.lowerBound
        width = columns.count * side
        height = rows.count * side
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
                            box: place, x: (column - columns.lowerBound) * side,
                            y: (row - rows.lowerBound) * side, width: side, height: side))
                }
            }
        }
    }

    /// How far a meridian is from the left of the picture of all the tiles, in pixels.
    public func x(of longitude: Double) -> Double {
        Self.across(longitude) * Self.world(side, at: zoom) - Double(firstColumn * side)
    }

    /// How far a parallel is from the top of it, in pixels. They are further apart the further from the equator.
    public func y(of latitude: Double) -> Double {
        Self.down(latitude) * Self.world(side, at: zoom) - Double(firstRow * side)
    }

    // MARK: - Web Mercator

    /// The whole world's side in pixels, in tiles of `side`.
    private static func world(_ side: Int, at zoom: Int) -> Double { Double(side) * Double(1 << zoom) }

    /// From 0 at the 180th meridian to 1 there again.
    private static func across(_ longitude: Double) -> Double { (longitude + 180) / 360 }

    /// From 0 at 85° north to 1 at 85° south.
    private static func down(_ latitude: Double) -> Double {
        (1 - asinh(tan(latitude * .pi / 180)) / .pi) / 2
    }

    private static func latitude(down: Double) -> Double { atan(sinh((1 - 2 * down) * .pi)) * 180 / .pi }
}
