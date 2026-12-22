import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// What Track Edges… does to a circuit's edges (#918).
@MainActor
@Suite("Adjusting a circuit's edges by hand (#918)")
struct TrackEdgeEditorTests {
    static let count = 200
    static let step = 4.0

    /// A circular lap 800 m round with a place every 4 m.
    static func line(open: Bool = false) -> EdgeLine {
        let points = (0..<count).map { index -> SIMD2<Double> in
            if open { return SIMD2(0, Double(index) * step) }
            let angle = Double(index) / Double(count) * 2 * .pi
            let radius = Double(count) * step / (2 * .pi)
            return SIMD2(radius * sin(angle), radius * cos(angle))
        }
        return EdgeLine(plane: .init(latitude0: 40, longitude0: -100), points: points, step: step)
    }

    static func offsets(
        _ offset: Double = 6, _ standing: EdgeOffsets.Standing = .known, on line: EdgeLine = line()
    ) -> EdgeOffsets {
        let places = [EdgeOffsets.Place](repeating: .init(offset: offset, standing: standing), count: line.count)
        return EdgeOffsets(line: line, left: places, right: places)
    }

    static let source = TrackEdges.Source(kind: .aerialPhoto, detail: "USGS NAIP, 2022")
    static let measured = Date(timeIntervalSince1970: 1_781_395_200)

    /// Edges 6 m either side, unsure on the right from the 50th place to the 59th and on the left across the
    /// start, from the 196th to the 3rd.
    static func editor() throws -> TrackEdgeEditor {
        var offsets = offsets()
        for index in 50..<60 { offsets.right[index].standing = .uncertain }
        for index in [196, 197, 198, 199, 0, 1, 2, 3] { offsets.left[index].standing = .uncertain }
        let kept = try #require(offsets.edges(source: source, measured: measured))
        return TrackEdgeEditor(
            kept: kept, offsets: offsets, estimate: Self.offsets(7, .estimated), photo: "USGS NAIP, 2022")
    }

    static func drawing() -> TrackEdgeEditor {
        let estimate = offsets(6, .estimated)
        return TrackEdgeEditor(kept: nil, offsets: estimate, estimate: estimate, photo: "USGS NAIP, 2022")
    }

    // MARK: - Dragging

    @Test func aDragTakesTheEdgeNearItAlongSmoothly() throws {
        let editor = try Self.editor()
        editor.drag(.init(side: .left, station: 100), to: 10)
        editor.endDrag()
        let moved = editor.offsets.left.map { $0.offset - 6 }
        #expect(abs(moved[100] - 4) < 1e-9)
        for away in 1...8 {
            #expect(abs(moved[100 - away] - moved[100 + away]) < 1e-9, "as much either way")
            #expect(moved[100 + away] <= moved[99 + away])
        }
        // Half of it 12 m off, none from 24 m on, and no kink where it begins.
        #expect(abs(moved[103] - 2) < 1e-9 && moved[106] == 0 && moved[94] == 0)
        #expect(moved[105] < 0.3)
        #expect(moved.enumerated().allSatisfy { abs($0.offset - 100) < 6 || $0.element == 0 })
        let untouched = try Self.editor()
        #expect(editor.offsets.right == untouched.offsets.right, "the other edge is left alone")
        #expect(editor.hasChanged && editor.isAdjustedByHand)
    }

    /// Every move of the pointer is from where the drag began: there and back leaves nothing behind.
    @Test func aDragThereAndBackChangesNothing() throws {
        let editor = try Self.editor()
        let undo = UndoManager()
        editor.undoManager = undo
        for offset in [6.5, 9, 12, 8, 6] { editor.drag(.init(side: .right, station: 52), to: offset) }
        editor.endDrag()
        #expect(!editor.hasChanged && !undo.canUndo)
        #expect(editor.stretches.count == 2, "and it is still to be looked at")
    }

    @Test func aDragAcrossTheStartReachesBothEnds() throws {
        let editor = try Self.editor()
        editor.drag(.init(side: .right, station: 1), to: 8)
        #expect(editor.offsets.right[197].offset > 6 && editor.offsets.right[5].offset > 6)
        // Not on a course whose ends are apart.
        let open = Self.offsets(on: Self.line(open: true))
        let course = TrackEdgeEditor(kept: nil, offsets: open, estimate: open, photo: nil)
        course.drag(.init(side: .right, station: 1), to: 8)
        #expect(course.offsets.right[197].offset == 6 && course.offsets.right[0].offset > 6)
    }

    @Test func theEdgesStayApartAndWithinReach() throws {
        let editor = try Self.editor()
        editor.drag(.init(side: .left, station: 100), to: 90)
        #expect(editor.offsets.left[100].offset == TrackEdgeEditor.range.upperBound)
        editor.drag(.init(side: .left, station: 100), to: -90)
        #expect(editor.offsets.left[100].offset == TrackEdgeEditor.narrowestRoad - 6)
        editor.drag(.init(side: .left, station: 100), to: .nan)
        #expect(editor.offsets.left[100].offset == 6)
        editor.endDrag()
    }

    // MARK: - From the keyboard

    @Test func theKeyboardMovesAlongAnEdgeAndMovesIt() throws {
        let editor = try Self.editor()
        editor.nudgeSelected(by: 1)
        #expect(!editor.hasChanged, "with nothing selected nothing moves")
        editor.step(by: 1)
        #expect(editor.selected == .init(side: .left, station: 0))
        editor.step(by: -1)
        #expect(editor.selected == .init(side: .left, station: 199), "round the lap")
        editor.selectOtherSide()
        editor.step(by: -99)
        #expect(editor.selected == .init(side: .right, station: 100))
        editor.nudgeSelected(by: TrackEdgeEditor.nudgeMeters)
        editor.nudgeSelected(by: TrackEdgeEditor.largeNudgeMeters)
        #expect(editor.offset(at: .init(side: .right, station: 100)) == 7.25)
        editor.nudgeSelected(by: -TrackEdgeEditor.nudgeMeters)
        #expect(editor.offset(at: .init(side: .right, station: 100)) == 7)
        #expect(editor.distance(of: 100) == 400)
    }

    // MARK: - What is to be looked at

    @Test func theStretchesAreGoneThroughInTurn() throws {
        let editor = try Self.editor()
        #expect(editor.stretches.map(\.first) == [50, 196] && editor.stretches.map(\.count) == [10, 8])
        editor.selectStretch(forward: true)
        #expect(editor.selected == .init(side: .right, station: 55))
        editor.selectStretch(forward: true)
        #expect(editor.selected == .init(side: .left, station: 0))
        editor.selectStretch(forward: true)
        #expect(editor.selected == .init(side: .right, station: 55), "round again")
        editor.selectStretch(forward: false)
        #expect(editor.selected == .init(side: .left, station: 0))
        // From a place on none of them, the next one on and the one before.
        editor.selected = .init(side: .left, station: 100)
        editor.selectStretch(forward: true)
        #expect(editor.selected?.side == .left)
        editor.selected = .init(side: .left, station: 100)
        editor.selectStretch(forward: false)
        #expect(editor.selected?.side == .right)
    }

    @Test func aStretchPutRightOrConfirmedIsNoLongerInDoubt() throws {
        let editor = try Self.editor()
        editor.selected = .init(side: .right, station: 51)
        editor.nudgeSelected(by: 0.25)
        #expect(editor.stretches.map(\.side) == [.left], "the whole stretch, not only what moved")
        editor.selected = .init(side: .left, station: 100)
        editor.confirmSelectedStretch()
        #expect(editor.stretches.count == 1, "not on a stretch")
        editor.selected = .init(side: .left, station: 2)
        editor.confirmSelectedStretch()
        #expect(editor.stretches.isEmpty && editor.offsets.left == Self.offsets().left)
        let result = try #require(editor.result())
        #expect(result.uncertain.isEmpty && result.adjustedByHand)
        #expect(result.source == Self.source && result.measured == Self.measured)
        editor.selectStretch(forward: true)
        #expect(editor.selected == .init(side: .left, station: 2), "nothing to go to")
    }

    /// A drag beside a stretch in doubt moves a little of it, which is not looking at it.
    @Test func aDragBesideAStretchLeavesItInDoubt() throws {
        let editor = try Self.editor()
        editor.drag(.init(side: .right, station: 47), to: 8)
        editor.endDrag()
        #expect(editor.stretches.count == 2 && editor.offsets.right[50].offset > 6)
    }

    // MARK: - With no edges to begin from

    @Test func edgesDrawnFromNothingAreKeptWhereTheyWereDrawn() throws {
        let editor = Self.drawing()
        #expect(editor.stretches.map(\.count) == [200, 200] && !editor.hasEdges && editor.result() == nil)
        for station in stride(from: 20, to: 60, by: 4) {
            editor.drag(.init(side: .left, station: station), to: 8)
            editor.endDrag()
        }
        let result = try #require(editor.result())
        #expect(result.source == .init(kind: .drawn, detail: "USGS NAIP, 2022") && result.adjustedByHand)
        #expect(result.right.isEmpty, "nobody has said anything of the right edge")
        #expect((40...60).contains(result.left.count), "\(result.left.count) of 200 places")
        #expect(result.uncertain.isEmpty)
    }

    @Test func theEstimateCanBeConfirmed() throws {
        let editor = Self.drawing()
        editor.selected = .init(side: .right, station: 9)
        editor.confirmSelectedStretch()
        let result = try #require(editor.result())
        #expect(result.right.count == 200 && result.left.isEmpty)
    }

    // MARK: - Undo

    @Test func eachChangeIsAStepOfUndo() throws {
        let editor = try Self.editor()
        let undo = UndoManager()
        undo.groupsByEvent = false
        editor.undoManager = undo
        func step(_ body: () -> Void) {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
        }
        let before = editor.offsets
        let spot = TrackEdgeEditor.Spot(side: .right, station: 55)
        step {
            for offset in [7.0, 8, 9] { editor.drag(spot, to: offset) }
            editor.endDrag()
        }
        #expect(undo.undoActionName == "Move Edge" && editor.stretches.count == 1)
        let dragged = editor.offsets
        step { editor.selectStretch(forward: true) }
        step { editor.confirmSelectedStretch() }
        #expect(undo.undoActionName == "Confirm Edge" && editor.stretches.isEmpty)
        undo.undo()
        #expect(editor.offsets == dragged)
        undo.undo()
        undo.undo()
        #expect(editor.offsets == before && !editor.hasChanged, "one step for the whole drag")
        undo.redo()
        #expect(editor.offsets == dragged && editor.hasChanged)
        editor.forgetUndo()
        #expect(!undo.canUndo)
    }

    @Test func measuringAgainAndRemovingCanBeUndone() throws {
        let editor = try Self.editor()
        let undo = UndoManager()
        editor.undoManager = undo
        editor.selected = .init(side: .right, station: 55)
        editor.nudgeSelected(by: 1)
        let fresh = Self.offsets(5)
        let later = Date(timeIntervalSince1970: 1_790_000_000)
        editor.replace(with: try #require(fresh.edges(source: Self.source, measured: later)), offsets: fresh)
        #expect(undo.undoActionName == "Measure Again" && !editor.isAdjustedByHand && editor.stretches.isEmpty)
        #expect(editor.result()?.measured == later && editor.result()?.adjustedByHand == false)
        editor.removeEdges()
        #expect(undo.undoActionName == "Remove Edges" && editor.hasChanged && !editor.hasEdges)
        #expect(editor.result() == nil && editor.offsets == Self.offsets(7, .estimated))
        // All in one event, so one undo takes the three back.
        undo.undo()
        let untouched = try Self.editor()
        #expect(!editor.hasChanged && editor.result() == untouched.result())
    }

    /// Reading edges along a lap and writing them again moves every point by a hair: Done with nothing
    /// changed keeps the very ones there were.
    @Test func nothingChangedIsNothingKeptAnew() throws {
        let kept = try #require(Self.offsets().edges(source: Self.source, measured: Self.measured))
        let read = Self.offsets(6.01)
        let editor = TrackEdgeEditor(kept: kept, offsets: read, estimate: read, photo: nil)
        editor.selectOtherSide()
        #expect(!editor.hasChanged && editor.result() == kept)
    }
}
