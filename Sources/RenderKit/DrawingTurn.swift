import CoreGraphics
import Foundation

/// One drawing at a time in the whole process (#987).
///
/// Core Graphics keeps what it needs for the soft edges of translucent fills, strokes and text in one table for the
/// process, with room for about eight colours. A frame's overlays use more, a G-force meter's trail alone has twelve.
/// When two threads draw at once, one can then replace the entry the other is reading, and a few edge pixels come out
/// with the other colour's strength: an export's frames while the preview draws its own. An opaque fill does not use the
/// table, nor does what one thread draws disturb itself.
///
/// Every bitmap that translucent things are drawn into is drawn within turns. Nothing whose time is not ours is
/// done within one, a user's script above all: every other window's preview, an export and the thumbnails would wait for it.
/// Turns nest, as a gauge's face is drawn into a cache in the middle of a frame.
public enum DrawingTurn {
    private static let lock = TurnLock()

    public static func take<Result>(_ draw: () throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try draw()
    }
}

/// A recursive lock that whoever has waited longest is given. `NSRecursiveLock` may be taken again and again by a thread
/// that has just given it up, thousands of times while another waits.
private final class TurnLock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)

    init() {
        var attributes = pthread_mutexattr_t()
        pthread_mutexattr_init(&attributes)
        pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_RECURSIVE)
        pthread_mutexattr_setpolicy_np(&attributes, PTHREAD_MUTEX_POLICY_FAIRSHARE_NP)
        pthread_mutex_init(mutex, &attributes)
        pthread_mutexattr_destroy(&attributes)
    }

    deinit {
        pthread_mutex_destroy(mutex)
        mutex.deallocate()
    }

    func lock() { pthread_mutex_lock(mutex) }
    func unlock() { pthread_mutex_unlock(mutex) }
}

extension OverlayDrawing {
    public var takesItsOwnTurns: Bool { false }
}

extension [any OverlayDrawing] {
    /// Draws them in order: within one turn, given up for those that take their own. Not to be called within a turn.
    func drawInTurns(in context: CGContext, size: CGSize, time: Double) {
        func draw(_ overlay: any OverlayDrawing) {
            context.saveGState()
            overlay.draw(in: context, size: size, time: time)
            context.restoreGState()
        }
        var rest = self[...]
        while let first = rest.first {
            if first.takesItsOwnTurns {
                draw(first)
                rest.removeFirst()
            } else {
                let together = rest.prefix { !$0.takesItsOwnTurns }
                DrawingTurn.take { together.forEach(draw) }
                rest.removeFirst(together.count)
            }
        }
    }
}
