import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// What the circuit's card and Track Edges… say of the edges (#918).
@MainActor
@Suite("What is said of a circuit's edges (#918)")
struct CircuitEdgesLineTests {
    static func edges(_ kind: TrackEdges.Source.Kind, byHand: Bool = false, unsure: Int = 0) -> TrackEdges? {
        var offsets = TrackEdgeEditorTests.offsets()
        for index in 0..<unsure { offsets.right[index * 10 + 3].standing = .uncertain }
        return offsets.edges(source: .init(kind: kind), adjustedByHand: byHand)
    }

    @Test func whereTheyComeFromAndWhatIsToBeChecked() {
        #expect(CircuitEdgesLine.make(nil) == nil)
        #expect(CircuitEdgesLine.make(Self.edges(.aerialPhoto)) == "Track edges measured from the aerial photo.")
        #expect(
            CircuitEdgesLine.make(Self.edges(.aerialPhoto, unsure: 1))
                == "Track edges measured from the aerial photo; 1 stretch to check.")
        #expect(
            CircuitEdgesLine.make(Self.edges(.aerialPhoto, byHand: true, unsure: 2))
                == "Track edges measured from the aerial photo and adjusted by hand; 2 stretches to check.")
        #expect(CircuitEdgesLine.make(Self.edges(.drawn, byHand: true)) == "Track edges drawn by hand.")
        #expect(CircuitEdgesLine.make(Self.edges(.edgeLaps)) == "Track edges kept for this circuit.")
        #expect(CircuitEdgesLine.count(0) == "Nothing to check")
    }

    /// The card counts what the sheet will: the gaps where an edge is not known too.
    @Test func gapsAreCounted() throws {
        var offsets = TrackEdgeEditorTests.offsets()
        for index in 20..<60 { offsets.left[index].standing = .estimated }
        for index in [198, 199, 0, 1] { offsets.left[index].standing = .uncertain }
        #expect(try #require(offsets.edges(source: .init(kind: .aerialPhoto))).stretchesToCheck == 2)
        offsets.right = offsets.right.map { .init(offset: $0.offset, standing: .estimated) }
        #expect(try #require(offsets.edges(source: .init(kind: .aerialPhoto))).stretchesToCheck == 3)
    }

    @Test func aPlaceIsSaidInTheUnitsInUse() throws {
        let editor = try TrackEdgeEditorTests.editor()
        let spot = TrackEdgeEditor.Spot(side: .right, station: 52)
        #expect(editor.words(for: spot) == "Right edge, 208 m into the lap: 6.00 m from the line, to check")
        #expect(
            editor.words(for: spot, in: .feet) == "Right edge, 682 ft into the lap: 19.7 ft from the line, to check")
        editor.selected = spot
        editor.nudgeSelected(by: 0.25)
        #expect(editor.words(for: spot) == "Right edge, 208 m into the lap: 6.25 m from the line")
        let left = try #require(editor.stretches.first)
        #expect(editor.words(for: left) == "Stretch to check on the left edge, 784 m into the lap, 32 m long")
        #expect(
            TrackEdgeEditorTests.drawing().words(for: .init(side: .left, station: 0))
                == "Left edge, 0 m into the lap: 6.00 m from the line, estimated")
    }
}
