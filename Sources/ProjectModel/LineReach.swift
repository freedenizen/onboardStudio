import CoreGraphics
import Foundation

/// Where a click on the circuit's line in Name Turns… puts a turn (#794, #819).
///
/// The reach was measured to the lap's points, 5 m apart, and not to the line drawn between them:
/// zoomed in, where those points stand further apart than the reach, a click on the drawn line
/// between two of them added nothing. It is measured to the line itself now, and the point of the
/// lap a turn goes to is the nearer end of the stretch under the click.
public enum LineReach {
    /// The point of `points`, a line drawn through them in order, nearest `location`, when the
    /// line passes within `reach` of it; `nil` when it does not.
    public static func index(near location: CGPoint, on points: [CGPoint], within reach: CGFloat) -> Int? {
        guard let first = points.first else { return nil }
        guard points.count > 1 else { return distance(first, location) <= reach ? 0 : nil }
        var best: (index: Int, distance: CGFloat)?
        for index in 0..<(points.count - 1) {
            let start = points[index]
            let end = points[index + 1]
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = dx * dx + dy * dy
            let along =
                length > 0 ? min(max(((location.x - start.x) * dx + (location.y - start.y) * dy) / length, 0), 1) : 0
            let foot = CGPoint(x: start.x + along * dx, y: start.y + along * dy)
            let gap = distance(foot, location)
            if gap < (best?.distance ?? .infinity) { best = (along < 0.5 ? index : index + 1, gap) }
        }
        guard let best, best.distance <= reach else { return nil }
        return best.index
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
