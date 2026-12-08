import Foundation

/// A third of a window, as a tour's callout thinks of it: the sidebar's side, the middle, the
/// inspector's side.
public enum TourRegion: Sendable, CaseIterable {
    case leading, center, trailing
}

/// Where a tour's callout goes.
public enum TourPlacement {
    /// The region a callout sits in so that it is on none of `subjects`, the parts of the window
    /// it is talking about: the middle when that is free, else the trailing side, else the
    /// leading. The cards used to sit on what they described — the first over the sidebar it
    /// introduced and the button it said to press (#672).
    public static func card(avoiding subjects: Set<TourRegion>) -> TourRegion {
        [TourRegion.center, .trailing, .leading].first { !subjects.contains($0) } ?? .center
    }

    /// How far in from the tour's leading edge a callout sits to be just beside a column — the
    /// Logbook's sidebar — whose trailing edge is at `columnEdge`, with the tour's own leading edge
    /// at `tourStart` in the same coordinates: `gap` past the column. `nil` when the column is out
    /// of sight (hidden, or not yet laid out), and the callout goes back to its third of the
    /// window. The Logbook's first card said "the sidebar" from the far side of the window, on
    /// the Getting Started list, while the other two sat beside what they describe (#761).
    public static func inset(
        besideColumnEndingAt columnEdge: Double, tourStart: Double, gap: Double = 16, minimumColumn: Double = 80
    ) -> Double? {
        let column = columnEdge - tourStart
        guard column.isFinite, column >= minimumColumn else { return nil }
        return column + gap
    }

    /// The third of the window a callout beside the leading column is in, for the way it points:
    /// the middle, just past the sidebar. The Logbook's first card points back at the sidebar from
    /// there; its Sessions card, there in an empty logbook (#806), is on the middle it describes
    /// and points nowhere.
    public static let besideLeadingColumn = TourRegion.center

    /// Which way a callout in `card` points to show `subject`: -1 towards the leading side, 1
    /// towards the trailing, 0 when it is on it (which `card(avoiding:)` never chooses, and a card
    /// beside the leading column does only when it is about the middle).
    public static func direction(from card: TourRegion, to subject: TourRegion) -> Int {
        let order: [TourRegion] = [.leading, .center, .trailing]
        guard let here = order.firstIndex(of: card), let there = order.firstIndex(of: subject) else { return 0 }
        return (there - here).signum()
    }
}
