import Foundation

/// One drawing at a time in the whole process (#987).
///
/// Core Graphics keeps what it needs for the soft edges of translucent fills, strokes and text in one table for the
/// process, with room for about eight colours. A frame's overlays use more, a G-force meter's trail alone has twelve.
/// When two threads draw at once, one can then replace the entry the other is reading, and a few edge pixels come out
/// with the other colour's strength: an export's frames while the preview draws its own. An opaque fill does not use the
/// table, nor does what one thread draws disturb itself.
///
/// Every bitmap that translucent things are drawn into is drawn within a turn. Turns nest, as a gauge's face is drawn
/// into a cache in the middle of a frame.
enum DrawingTurn {
    private static let lock = NSRecursiveLock()

    static func take<Result>(_ draw: () throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try draw()
    }
}
