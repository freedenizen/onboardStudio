import CoreGraphics
import Foundation
import ImageIO
import ProjectModel
import UniformTypeIdentifiers

/// An aerial photo asked for in pieces, put together again (#942).
enum PictureParts {
    struct Part {
        let piece: AerialPhotoLookup.Piece
        let image: CGImage
    }

    /// The pieces in one picture, each pixel as it came; `nil` with none, or with no memory for it.
    static func join(_ parts: [Part]) -> CGImage? {
        let width = parts.map { $0.piece.x + $0.piece.width }.max() ?? 0
        let height = parts.map { $0.piece.y + $0.piece.height }.max() ?? 0
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        draw(parts, in: context, height: height)
        return context.makeImage()
    }

    /// Each part where it goes in a context `height` pixels high.
    static func draw(_ parts: [Part], in context: CGContext, height: Int) {
        context.interpolationQuality = .none
        for part in parts {
            // The context counts from the bottom, and a piece from the top.
            let frame = CGRect(
                x: part.piece.x, y: height - part.piece.y - part.piece.height, width: part.piece.width,
                height: part.piece.height)
            context.draw(part.image, in: frame)
        }
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        // The pieces have been through it once already.
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
