import SwiftUI

/// The room in the Logbook's middle column that a day's unfolded clips may take (#758), from
/// heights that do not depend on the list's own: the column's, what stands between the day's header
/// and the sessions table, and what stands under the table. The list's top is measured in the
/// header, as it does not move when the list grows either.
///
/// A height worked out from the list's and the table's as laid out depended on itself: on CI's
/// macOS 27 the two never settled, and the app spent every moment laying the column out again
/// (`612212a`; the spindump showed the main thread busy in `TrackDayHeader.body` and stack layout,
/// and the next click timed out). So nothing here is measured from what the list resizes, each
/// value is rounded to a point, and it is written only when it moves by more than one.
@MainActor @Observable final class LogbookColumnRoom {
    /// The coordinate space of the column's content, which the header's list is placed in.
    static let space = "logbook.column"

    private(set) var column = 0.0
    private(set) var between = 0.0
    private(set) var below = 0.0
    /// Whether the column is the sessions table's: no table, nothing to keep in view.
    private(set) var hasTable = false

    // Each assigns only on a change: an @Observable property set to its own value still tells
    // every view that reads it to draw again.
    func setColumn(_ height: Double) { if let moved = Self.moved(column, height) { column = moved } }
    func setBetween(_ height: Double) { if let moved = Self.moved(between, height) { between = moved } }
    func setBelow(_ height: Double) { if let moved = Self.moved(below, height) { below = moved } }
    func setHasTable(_ shown: Bool) { if hasTable != shown { hasTable = shown } }

    /// `new` rounded to a point when it moved from `old` by more than one; else `nil`.
    nonisolated static func moved(_ old: Double, _ new: Double) -> Double? {
        let rounded = new.rounded()
        return abs(rounded - old) > 1 ? rounded : nil
    }
}
