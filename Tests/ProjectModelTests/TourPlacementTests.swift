import Testing

@testable import ProjectModel

/// A tour's callout is never on what it describes (#672).
@Suite("Tour callouts (#672)")
struct TourPlacementTests {
    @Test func aCalloutIsOffEverythingItTalksAbout() {
        for first in TourRegion.allCases {
            #expect(TourPlacement.card(avoiding: [first]) != first)
            for second in TourRegion.allCases where second != first {
                let card = TourPlacement.card(avoiding: [first, second])
                #expect(card != first && card != second)
            }
        }
    }

    @Test func theMiddleIsTakenWhenItIsFree() {
        #expect(TourPlacement.card(avoiding: [.leading]) == .center)
        #expect(TourPlacement.card(avoiding: [.trailing]) == .center)
        // The Logbook's first step: the sidebar, and the button in the middle it says to press.
        #expect(TourPlacement.card(avoiding: [.leading, .center]) == .trailing)
        #expect(TourPlacement.card(avoiding: [.center]) == .trailing)
    }

    /// The Logbook's first card sits just past the sidebar's edge, wherever that is (#761).
    @Test func aCalloutBesideAColumnStartsPastItsEdge() {
        #expect(TourPlacement.inset(besideColumnEndingAt: 200, tourStart: 0) == 216)
        #expect(TourPlacement.inset(besideColumnEndingAt: 280, tourStart: 30, gap: 10) == 260)
        // A hidden sidebar, or one not laid out yet: back to its third of the window.
        #expect(TourPlacement.inset(besideColumnEndingAt: 0, tourStart: 0) == nil)
        #expect(TourPlacement.inset(besideColumnEndingAt: 40, tourStart: 0) == nil)
        #expect(TourPlacement.inset(besideColumnEndingAt: .nan, tourStart: 0) == nil)
    }

    @Test func aCalloutPointsTowardsItsSubject() {
        #expect(TourPlacement.direction(from: .center, to: .leading) == -1)
        #expect(TourPlacement.direction(from: .trailing, to: .leading) == -1)
        #expect(TourPlacement.direction(from: .center, to: .trailing) == 1)
        #expect(TourPlacement.direction(from: .leading, to: .center) == 1)
        #expect(TourPlacement.direction(from: .center, to: .center) == 0)
    }

    /// Beside the sidebar, the Logbook's first card points back at it; the Sessions card, there in
    /// an empty logbook (#806), is on the middle it talks about and points nowhere.
    @Test func aCalloutBesideTheSidebarPointsFromTheMiddle() {
        #expect(TourPlacement.direction(from: TourPlacement.besideLeadingColumn, to: .leading) == -1)
        #expect(TourPlacement.direction(from: TourPlacement.besideLeadingColumn, to: .center) == 0)
        #expect(TourPlacement.direction(from: TourPlacement.besideLeadingColumn, to: .trailing) == 1)
    }
}

/// The editor's tour leaves its Getting Started list in view while the list is showing (#820).
@Suite("The editor's tour and Getting Started (#820)")
struct EditorTourTests {
    @Test func noCardSitsOnTheListWhileItShows() {
        let cards = EditorTour.cards(gettingStartedShowing: true)
        #expect(cards.count == EditorTour.subjects.count)
        for (card, subjects) in zip(cards, EditorTour.subjects) {
            #expect(card != .trailing)
            #expect(!subjects.contains(card))
        }
        // Sidebar: in the middle. Preview: over the sidebar, which the first card showed.
        // Inspector: in the middle, pointing at the list.
        #expect(cards == [.center, .leading, .center])
    }

    @Test func withTheListOutOfSightThePreviewCardIsBesideIt() {
        #expect(EditorTour.cards(gettingStartedShowing: false) == [.center, .trailing, .center])
    }
}
