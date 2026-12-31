import CoreGraphics
import Foundation

/// Caches expensive static imagery (gauge faces, track outlines) keyed by a string that must
/// change whenever the drawing would (size and parameters). Thread-safe.
public final class RenderCache: @unchecked Sendable {
    private let lock = NSLock()
    private var images: [String: CGImage] = [:]
    private var values: [String: any Sendable] = [:]

    public init() {}

    /// Returns the cached image for `key`, or builds it by drawing `size` pixels with `draw`
    /// (top-left origin, transparent background), within a `DrawingTurn` unless it takes its own.
    public func image(
        for key: String, size: CGSize, takesItsOwnTurns: Bool = false, draw: (CGContext, CGSize) -> Void
    ) -> CGImage? {
        lock.lock()
        if let cached = images[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: PixelBuffers.colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let drawn = CGSize(width: width, height: height)
        if takesItsOwnTurns { draw(context, drawn) } else { DrawingTurn.take { draw(context, drawn) } }
        guard let image = context.makeImage() else { return nil }
        lock.lock()
        images[key] = image
        lock.unlock()
        return image
    }

    /// A value and not an optional one, so that nothing kept can be told from nothing made.
    private struct Kept<Value: Sendable>: Sendable { let value: Value? }

    /// Something worked out once for the drawings that need it, keyed as an image is. `nil` is kept too: a
    /// thing that cannot be made is not tried again every frame.
    func value<Value: Sendable>(for key: String, make: () -> Value?) -> Value? {
        lock.lock()
        let kept = values[key] as? Kept<Value>
        lock.unlock()
        if let kept { return kept.value }
        let made = make()
        lock.lock()
        values[key] = Kept(value: made)
        lock.unlock()
        return made
    }

    /// Draws a cached image into `rect` of a top-left-origin context.
    public func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }
}
