import CoreGraphics
import Foundation

/// A picture's pixels as bytes to read (#918): red, green, blue and opacity, eight bits each, the top
/// row first, the colours multiplied by the opacity.
public struct PicturePixels: Sendable {
    public let width: Int
    public let height: Int
    /// `width * height * 4` of them, row after row with nothing between.
    public let bytes: [UInt8]

    /// `image` in sRGB, scaled down to at most `maximumSide` pixels a side when one is given; `nil`
    /// when there is no memory for it.
    public init?(_ image: CGImage, maximumSide: Int? = nil) {
        let scale = min(1, maximumSide.map { Double($0) / Double(max(image.width, image.height, 1)) } ?? 1)
        let width = max(Int((Double(image.width) * scale).rounded()), 1)
        let height = max(Int((Double(image.height) * scale).rounded()), 1)
        self.init(width: width, height: height, background: 0) { context in
            context.interpolationQuality = scale < 1 ? .medium : .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// What `draw` draws in sRGB on `background`, 255 being white and 0 nothing; `nil` when there is no memory
    /// for it.
    init?(width: Int, height: Int, background: UInt8 = 255, draw: (CGContext) -> Void) {
        var bytes = [UInt8](repeating: background, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: Self.colours,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            draw(context)
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, bytes: bytes)
    }

    private static var colours: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB() }

    /// These pixels as a picture with no opacity of its own.
    var image: CGImage? {
        CGDataProvider(data: Data(bytes) as CFData).flatMap { provider in
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: Self.colours, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    /// Pixels already as bytes, `width * height * 4` of them.
    init(width: Int, height: Int, bytes: [UInt8]) {
        precondition(bytes.count == width * height * 4, "\(bytes.count) bytes for \(width) × \(height)")
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    /// How many pixels are there and not white, which is what a service that cannot leave a pixel out puts
    /// where it has no photo (#942). Of the three colours, `white` and more is.
    public func opaqueNotWhiteCount(white: UInt8 = 254) -> Int {
        stride(from: 0, to: bytes.count, by: 4).reduce(0) { count, at in
            let isWhite = bytes[at] >= white && bytes[at + 1] >= white && bytes[at + 2] >= white
            return count + (bytes[at + 3] >= 128 && !isWhite ? 1 : 0)
        }
    }

    /// How many pixels are more there than not.
    public var opaqueCount: Int {
        stride(from: 3, to: bytes.count, by: 4).reduce(0) { $0 + (bytes[$1] >= 128 ? 1 : 0) }
    }
}
