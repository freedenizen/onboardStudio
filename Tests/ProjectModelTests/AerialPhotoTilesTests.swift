import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #942: which Web Mercator tiles a circuit's box is on, how far in, and where on them a place is. The numbers of
/// the tiles are from the formula as every web map has it, worked out apart from the app.
@Suite("Aerial photos in tiles (#942)")
struct AerialPhotoTilesTests {
    static let deep = AerialPhotoTiles(order: .columnFirst, ending: "jpg", zooms: 0...19)

    /// A box of so many degrees round a place.
    static func box(_ longitude: Double, _ latitude: Double, _ width: Double = 0.012, _ height: Double = 0.01)
        throws -> GeoBox
    {
        try #require(
            GeoBox(
                west: longitude - width / 2, south: latitude - height / 2, east: longitude + width / 2,
                north: latitude + height / 2))
    }

    /// Metres of ground in a tile's pixel.
    static func metres(_ zoom: Int, _ latitude: Double) -> Double {
        156_543.034 * cos(latitude * .pi / 180) / Double(1 << zoom)
    }

    @Test(arguments: [(0.0, 18), (34.8417, 18), (47.2197, 18), (52.0, 17), (60.0, 17)])
    func theZoomIsTheOneNearestTheSizeOfAPixel(latitude: Double, zoom: Int) throws {
        let grid = AerialPhotoTileGrid(covering: try Self.box(15, latitude), of: Self.deep)
        #expect(grid.zoom == zoom)
        let off = abs(Self.metres(zoom, latitude) - 0.6)
        #expect(off <= abs(Self.metres(zoom - 1, latitude) - 0.6) && off <= abs(Self.metres(zoom + 1, latitude) - 0.6))
    }

    /// Where a service goes no further in, its finest is asked for; and a circuit too large for 0.6 m a pixel is
    /// asked for less finely.
    @Test func theZoomKeepsToWhatThereIsAndToTheSizeOfThePicture() throws {
        let coarse = AerialPhotoTiles(order: .columnFirst, ending: "jpg", zooms: 8...16)
        #expect(AerialPhotoTileGrid(covering: try Self.box(15, 35), of: coarse).zoom == 16)
        #expect(AerialPhotoTileGrid(covering: try Self.box(15, 35, 0.04, 0.035), of: Self.deep).zoom == 17)
        #expect(AerialPhotoTileGrid(covering: try Self.box(15, 35, 0.15, 0.13), of: Self.deep).zoom == 15)
    }

    /// Coarser tiles than the picture's pixels make a smaller picture and not a blurred one: a pixel for each of
    /// theirs from north to south, over the same box.
    @Test func coarserTilesMakeASmallerPicture() throws {
        let box = try Self.box(15, 35)
        let usual = AerialPhotoLookup.pixelSize(of: box)
        let nearest = AerialPhotoTileGrid(covering: box, of: Self.deep)
        #expect(nearest.pictureWidth == usual.width && nearest.pictureHeight == usual.height)
        for steps in 1...3 {
            let grid = AerialPhotoTileGrid(covering: box, of: Self.deep, finest: nearest.zoom - steps)
            #expect(grid.zoom == nearest.zoom - steps)
            let ground = box.heightMeters / Double(grid.pictureHeight)
            // The app's metres to a degree are a rounder number than the formula's.
            if steps > 1 { #expect(abs(ground / Self.metres(grid.zoom, 35) - 1) < 0.02, "\(ground)") }
            #expect(abs(Double(grid.pictureWidth) / Double(grid.pictureHeight) - 1.2) < 0.01)
        }
        // No coarser than a service has, whatever is asked for.
        #expect(
            AerialPhotoTileGrid(covering: box, of: .init(order: .rowFirst, ending: "jpg", zooms: 14...18), finest: 3)
                .zoom == 14)
    }

    @Test(arguments: [
        (0.001, -0.001, 18, 131_072, 131_072), (136.5389, 34.8417, 18, 230_496, 103_975),
        (25.0, 60.0, 17, 74_638, 38_063), (14.7647, 47.2197, 18, 141_823, 91_967),
    ])
    func theTilesCoverTheBoxAndNoMore(
        longitude: Double, latitude: Double, zoom: Int, column: Int, row: Int
    ) throws {
        let box = try Self.box(longitude, latitude)
        let grid = AerialPhotoTileGrid(covering: box, of: Self.deep)
        let tiles = grid.tiles
        #expect(grid.zoom == zoom)
        let own = try #require(tiles.first { $0.column == column && $0.row == row })
        #expect(own.piece.box.west <= longitude && own.piece.box.east >= longitude)
        #expect(own.piece.box.south <= latitude && own.piece.box.north >= latitude)
        // All of the box is on them, and every one has some of it.
        let first = try #require(tiles.first)
        let last = try #require(tiles.last)
        #expect(first.piece.box.west <= box.west && first.piece.box.north >= box.north)
        #expect(last.piece.box.east >= box.east && last.piece.box.south <= box.south)
        #expect(
            tiles.allSatisfy {
                $0.piece.box.west < box.east && $0.piece.box.east > box.west && $0.piece.box.south < box.north
                    && $0.piece.box.north > box.south
            })
        // They fill a picture of their own without a gap.
        #expect(grid.width * grid.height == tiles.count * 256 * 256)
        #expect(Set(tiles.map { [$0.piece.x, $0.piece.y] }).count == tiles.count)
        // A tile's corner is where its pixels begin.
        for tile in tiles {
            #expect(abs(grid.x(of: tile.piece.box.west) - Double(tile.piece.x)) < 1e-3)
            #expect(abs(grid.y(of: tile.piece.box.north) - Double(tile.piece.y)) < 1e-3)
        }
    }

    @Test func aPlaceIsOnThePixelTheFormulaSays() throws {
        let grid = AerialPhotoTileGrid(covering: try Self.box(136.5389, 34.8417), of: Self.deep)
        let own = try #require(grid.tiles.first { $0.column == 230_496 && $0.row == 103_975 })
        #expect(abs(grid.x(of: 136.5389) - Double(own.piece.x) - 151.752) < 0.001)
        #expect(abs(grid.y(of: 34.8417) - Double(own.piece.y) - 64.89) < 0.001)
    }

    /// A box that ends where a tile does is not on the next.
    @Test func aSideOnATilesSideTakesInNoMore() throws {
        let whole = AerialPhotoTileGrid(covering: try Self.box(15, 35), of: Self.deep)
        let one = try #require(whole.tiles.first?.piece.box)
        let inside = try #require(
            GeoBox(west: one.west, south: one.south + 1e-9, east: one.east - 1e-9, north: one.north - 1e-9))
        let only = AerialPhotoTiles(order: .columnFirst, ending: "jpg", zooms: whole.zoom...whole.zoom)
        #expect(AerialPhotoTileGrid(covering: inside, of: only).tiles.count == 1)
    }

    /// No circuit asks for more tiles than this, from the equator to as far north as there are any.
    @Test func thereIsALimitToHowManyAreAskedFor() throws {
        var most = 0
        for latitude in stride(from: 0.0, through: 70, by: 5) {
            for side in [0.002, 0.01, 0.02, 0.0215, 0.03, 0.04, 0.08, 0.13] {
                let grid = AerialPhotoTileGrid(
                    covering: try Self.box(15, latitude, side / cos(latitude * .pi / 180), side), of: Self.deep)
                most = max(most, grid.tiles.count)
            }
        }
        #expect(most <= 676, "\(most)")
    }

    /// All that leaves the Mac for a tile: how far in, and which one.
    @Test func aTilesAddressIsItsNumbers() throws {
        func address(_ source: AerialPhotoSource, _ longitude: Double, _ latitude: Double) throws -> [String] {
            guard case .tiles(let tiles) = source.service else { return [] }
            let grid = AerialPhotoTileGrid(covering: try Self.box(longitude, latitude), of: tiles)
            return grid.tiles.map {
                AerialPhotoLookup.tileURL(for: $0, at: grid.zoom, as: tiles, from: source).absoluteString
            }
        }
        #expect(
            try address(.japan, 136.5389, 34.8417)
                .contains("https://cyberjapandata.gsi.go.jp/xyz/seamlessphoto/18/230496/103975.jpg"))
        // The row before the column.
        #expect(
            try address(.austria, 14.7647, 47.2197).contains(
                "https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/18/91967/141823.jpeg"))
    }

    @Test func anArcGISMapIsAskedForThePictureItself() throws {
        let box = try #require(GeoBox(west: 5.96, south: 50.43, east: 5.98, north: 50.445))
        let pieces = AerialPhotoLookup.pieces(of: box, from: .wallonia)
        #expect(pieces.count == 1)
        #expect(
            AerialPhotoLookup.exportURL(for: try #require(pieces.first), from: .wallonia).absoluteString
                == "https://geoservices.wallonie.be/arcgis/rest/services/IMAGERIE/ORTHO_LAST/MapServer/export"
                + "?bbox=5.96000000,50.43000000,5.98000000,50.44500000&bboxSR=4326&imageSR=4326&size=3685,2764"
                + "&format=jpg&f=image")
    }
}
