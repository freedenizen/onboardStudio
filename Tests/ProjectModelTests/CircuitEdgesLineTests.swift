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
    }

    /// Where an edge is not known is said, and not counted among the stretches to check.
    @Test func gapsAreSaidAndNotCounted() throws {
        var offsets = TrackEdgeEditorTests.offsets()
        for index in 20..<60 { offsets.left[index].standing = .estimated }
        for index in [198, 199, 0, 1] { offsets.left[index].standing = .uncertain }
        let gap = try #require(offsets.edges(source: .init(kind: .aerialPhoto)))
        #expect(gap.stretchesToCheck == 1 && gap.isPartUnmeasured)
        #expect(
            CircuitEdgesLine.make(gap)
                == "Track edges measured from the aerial photo; 1 stretch to check, and part of the edges not measured."
        )
        #expect(CircuitEdgesLine.toCheck(gap) == "1 stretch to check, and part of the edges not measured")
        // Nothing of one side.
        offsets.left = offsets.left.map { .init(offset: $0.offset, standing: .known) }
        offsets.right = offsets.right.map { .init(offset: $0.offset, standing: .estimated) }
        let side = try #require(offsets.edges(source: .init(kind: .aerialPhoto)))
        #expect(side.stretchesToCheck == 0 && side.isPartUnmeasured)
        #expect(
            CircuitEdgesLine.make(side)
                == "Track edges measured from the aerial photo; part of the edges not measured.")
        #expect(CircuitEdgesLine.toCheck(side) == "Part of the edges not measured")
        #expect(CircuitEdgesLine.toCheck(nil) == "Edges not measured")
        #expect(CircuitEdgesLine.toCheck(Self.edges(.aerialPhoto)) == "Nothing to check")
    }

    /// From the last point of a course to its first there is no road, and so nothing missing (#918).
    @Test func aCourseWithTwoEndsHasNoGapBetweenThem() throws {
        var course = TrackEdgeEditorTests.offsets(on: TrackEdgeEditorTests.line(open: true))
        #expect(try #require(course.edges(source: .init(kind: .aerialPhoto))).isPartUnmeasured == false)
        for index in 20..<60 { course.left[index].standing = .estimated }
        #expect(try #require(course.edges(source: .init(kind: .aerialPhoto))).isPartUnmeasured)
        // Round a circuit a gap across the start is one: the other edge says that it is a circuit.
        var circuit = TrackEdgeEditorTests.offsets()
        for index in Array(0..<15) + Array(185..<200) { circuit.left[index].standing = .estimated }
        #expect(try #require(circuit.edges(source: .init(kind: .aerialPhoto))).isPartUnmeasured)
    }

    /// Track Edges… says of the edges it opens on what the card says of them, however they read along the lap
    /// that is the best one now, and after a change what the card will say when it is kept.
    @Test func theSheetSaysWhatTheCardDoes() throws {
        let kept = try #require(Self.edges(.aerialPhoto, unsure: 3))
        var read = TrackEdgeEditorTests.offsets()
        read.right[3].standing = .uncertain
        let editor = TrackEdgeEditor(kept: kept, offsets: read, estimate: read, photo: nil)
        #expect(CircuitEdgesLine.toCheck(editor.result()) == "3 stretches to check")
        editor.drag(.init(side: .left, station: 100), to: 9)
        editor.endDrag()
        let changed = try #require(editor.result())
        #expect(CircuitEdgesLine.toCheck(changed) == "1 stretch to check")
        #expect(try #require(CircuitEdgesLine.make(changed)).hasSuffix("; 1 stretch to check."))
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
        #expect(
            try editor.words(for: #require(TrackEdgeEditorTests.drawing().stretches.last))
                == "Stretch not measured on the right edge, 0 m into the lap, 800 m long")
    }
}
