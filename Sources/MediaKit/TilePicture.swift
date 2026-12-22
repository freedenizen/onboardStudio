import CoreGraphics
import Foundation
import ProjectModel

/// A picture of a box in degrees made of Web Mercator tiles (#942).
///
/// Mercator stretches the ground the more the further from the equator, so a tile's rows are not as many degrees
/// apart as each other. Every row of the picture is therefore looked up where its latitude lies in the tiles,
/// and the picture is like any other source's: as many degrees to a pixel everywhere, over exactly the box.
enum TilePicture {
    /// The picture of `box`, of the size the grid says. A place whose tile is not in `parts` is white, as
    /// where a map service has no photo; `nil` with no memory for it.
    static func picture(
        of box: GeoBox, from parts: [PictureParts.Part], on grid: AerialPhotoTileGrid
    ) -> CGImage? {
        let joined = PicturePixels(width: grid.width, height: grid.height) { context in
            PictureParts.draw(parts, in: context, height: grid.height)
        }
        guard let joined else { return nil }
        let size = (width: grid.pictureWidth, height: grid.pictureHeight)
        let columns = (0..<size.width).map { column in
            let longitude = box.west + (box.east - box.west) * (Double(column) + 0.5) / Double(size.width)
            return Between(grid.x(of: longitude), of: joined.width)
        }
        let rows = (0..<size.height).map { row in
            let latitude = box.north - (box.north - box.south) * (Double(row) + 0.5) / Double(size.height)
            return Between(grid.y(of: latitude), of: joined.height)
        }
        return resampled(joined, columns: columns, rows: rows).image
    }

    /// The two pixels whose middles are to either side of a place, and how much of the second to take, of 256.
    private struct Between {
        let first: Int
        let second: Int
        let share: Int

        /// `place` is in pixels from the side, so the middle of the first one is at a half.
        init(_ place: Double, of count: Int) {
            let at = min(max(place - 0.5, 0), Double(count - 1))
            first = Int(at)
            second = min(first + 1, count - 1)
            share = Int(((at - Double(first)) * 256).rounded())
        }
    }

    private static func resampled(_ source: PicturePixels, columns: [Between], rows: [Between]) -> PicturePixels {
        var bytes = [UInt8](repeating: 255, count: columns.count * rows.count * 4)
        bytes.withUnsafeMutableBufferPointer { out in
            source.bytes.withUnsafeBufferPointer { pixels in
                var at = 0
                for row in rows {
                    let upper = row.first * source.width * 4
                    let lower = row.second * source.width * 4
                    for column in columns {
                        let (left, right) = (column.first * 4, column.second * 4)
                        for colour in 0..<3 {
                            let top =
                                Int(pixels[upper + left + colour]) * (256 - column.share)
                                + Int(pixels[upper + right + colour]) * column.share
                            let bottom =
                                Int(pixels[lower + left + colour]) * (256 - column.share)
                                + Int(pixels[lower + right + colour]) * column.share
                            out[at + colour] = UInt8((top * (256 - row.share) + bottom * row.share + 32_768) >> 16)
                        }
                        at += 4
                    }
                }
            }
        }
        return PicturePixels(width: columns.count, height: rows.count, bytes: bytes)
    }
}
