import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// What Track Edges… must not do (#918): count more after an edge was put right, go on from a drag that was taken
/// away, or change anything once its sheet has gone.
@MainActor
@Suite("What adjusting edges must not do (#918)")
struct TrackEdgeEditorSafetyTests {
    /// Wherever an edge is put right, no more is left to check than before it.
    @Test func noDragMakesMoreToCheck() throws {
        var offsets = TrackEdgeEditorTests.offsets()
        for index in 50..<60 { offsets.right[index].standing = .uncertain }
        // 300 m with no edge between two doubted stretches, and a hole too short to be a gap.
        for index in 80..<155 { offsets.right[index].standing = .estimated }
        for index in Array(74..<80) + Array(155..<160) { offsets.right[index].standing = .uncertain }
        for index in 20..<26 { offsets.right[index].standing = .estimated }
        let kept = try #require(
            offsets.edges(source: TrackEdgeEditorTests.source, measured: TrackEdgeEditorTests.measured))
        #expect(kept.stretchesToCheck == 3 && kept.isPartUnmeasured)
        for side in [TrackEdges.Side.left, .right] {
            for station in 0..<TrackEdgeEditorTests.count {
                let editor = TrackEdgeEditor(kept: kept, offsets: offsets, estimate: offsets, photo: nil)
                editor.drag(.init(side: side, station: station), to: 9)
                editor.endDrag()
                let result = try #require(editor.result())
                let isDoubted = offsets[side][station].standing == .uncertain
                #expect(result.stretchesToCheck == (isDoubted ? 2 : 3), "\(side) at \(station)")
                #expect(editor.stretches.filter { $0.standing == .uncertain }.count == result.stretchesToCheck)
            }
        }
        // Only what was dragged is known: the rest of the stretch still has no edge.
        let editor = TrackEdgeEditor(kept: kept, offsets: offsets, estimate: offsets, photo: nil)
        editor.drag(.init(side: .right, station: 117), to: 9)
        #expect(editor.offsets.right[117].standing == .known && editor.offsets.right[90].standing == .estimated)
        #expect(try #require(editor.result()).isPartUnmeasured)
    }

    /// A drag that was taken from the pointer never ends. The next one starts from the edges as they are then, not
    /// from where that one began, and nothing done between is lost.
    @Test func aDragThatNeverEndedIsNotCarriedOn() throws {
        let editor = try TrackEdgeEditorTests.editor()
        let undo = UndoManager()
        undo.groupsByEvent = false
        editor.undoManager = undo
        func step(_ body: () -> Void) {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
        }
        let (lost, between, next) = (100, 150, 20)
        func left(_ station: Int) -> Double { editor.offset(at: .init(side: .left, station: station)) }
        step {
            editor.beginDrag()
            editor.drag(.init(side: .left, station: lost), to: 9)
        }
        editor.selected = .init(side: .left, station: between)
        step { editor.nudgeSelected(by: 1) }
        step {
            editor.beginDrag()
            editor.drag(.init(side: .left, station: next), to: 8)
            editor.endDrag()
        }
        #expect(left(lost) == 9 && left(between) == 7 && left(next) == 8)
        undo.undo()
        #expect(left(lost) == 9 && left(between) == 7 && left(next) == 6, "only the last drag")
        // Undo while the pointer is down, and the drag goes on from there.
        editor.beginDrag()
        editor.drag(.init(side: .left, station: next), to: 12)
        undo.undo()
        editor.drag(.init(side: .left, station: next), to: 7)
        #expect(left(between) == 6 && left(next) == 7)
    }

    /// The measuring that was still running when the sheet went has nothing to change (#918).
    @Test func nothingChangesOnceTheSheetHasGone() throws {
        let editor = try TrackEdgeEditorTests.editor()
        let undo = UndoManager()
        undo.groupsByEvent = false
        editor.undoManager = undo
        editor.selected = .init(side: .right, station: 55)
        undo.beginUndoGrouping()
        editor.nudgeSelected(by: 1)
        undo.endUndoGrouping()
        #expect(undo.canUndo)
        editor.close()
        // Registering a step outside a group would raise, too.
        let left = editor.offsets
        let fresh = TrackEdgeEditorTests.offsets(5)
        editor.replace(with: try #require(fresh.edges(source: TrackEdgeEditorTests.source)), offsets: fresh)
        editor.nudgeSelected(by: 1)
        editor.confirmSelectedStretch()
        editor.removeEdges()
        editor.beginDrag()
        editor.drag(.init(side: .left, station: 9), to: 9)
        editor.endDrag()
        #expect(editor.offsets == left && !undo.canUndo && editor.isClosed)
    }
}
