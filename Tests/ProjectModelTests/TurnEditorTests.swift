import Foundation
import Importers
import TelemetryKit
import Testing

@testable import ProjectModel

/// #794: what Name Turns… edits — names alone until a turn is added or moved, then the circuit's
/// turns, every change to them a step of the sheet's Undo.
@Suite("Editing a circuit's turns (#794)")
@MainActor
struct TurnEditorTests {
    let session: TelemetrySession
    let profile: LapProfile
    let path: CornerDetector.Path
    let found: [Corner]

    init() throws {
        session = try RaceRenderCSVImporter().importSession(
            at: LogbookTrendsTests.fixture, options: SessionBuilder.Options())
        let best = try #require(LapDeltas.sessionBest(in: session))
        profile = try #require(LapProfile(lap: best, in: session))
        path = try #require(CornerDetector.Path(profile: profile, step: 5))
        found = session.detectedCorners(of: profile)
        try #require(found.count == 2)
    }

    func editor(pinned: [TurnName] = [], setByHand: Bool = false, undo: UndoManager? = nil) -> TurnEditor {
        let editor = TurnEditor(path: path, found: found, pinned: pinned, legacy: [], setByHand: setByHand)
        editor.undoManager = undo
        return editor
    }

    /// The point of the lap halfway along the straight between the two corners.
    var between: Int { Int(((found[0].endDistance + found[1].startDistance) / 2 / path.step).rounded()) }

    @Test func namingAloneKeepsTheCornersTheLapsFind() throws {
        let editor = editor()
        #expect(editor.turns.map(\.label) == ["1", "2"])
        #expect(editor.turns.map(\.found) == [1, 2])
        editor.setLabel("3a", of: editor.turns[1].id)
        let result = editor.result(found: found)
        #expect(!result.setByHand)
        #expect(result.names == CornerNaming.naming(found, as: ["1", "3a"], pinned: []))
    }

    @Test func anAddedTurnMakesTheListTheCircuitsTurns() throws {
        let editor = editor()
        let id = editor.addTurn(at: between)
        #expect(editor.setByHand)
        #expect(editor.selected == id)
        #expect(editor.turns.map(\.label) == ["1", "1a", "2"], "named after the turn before it")
        #expect(editor.turns[1].isAdded && !editor.turns[0].isAdded)
        let result = editor.result(found: found)
        #expect(result.setByHand)
        #expect(result.names.map(\.label) == ["1", "1a", "2"])
        // Measured on the lap where the driver put it.
        var handSet = session
        handSet.turnNames = result.names
        handSet.turnsSetByHand = true
        let turns = handSet.agreedCorners(of: profile)
        #expect(turns.count == 3)
        #expect(abs(turns[1].apexDistance - path.distances[between]) <= path.step)
    }

    @Test func aBlankTurnIsNotOneOfTheCircuitsTurns() throws {
        let editor = editor()
        editor.addTurn(at: between)
        editor.setLabel(" ", of: editor.turns[0].id)
        #expect(editor.result(found: found).names.map(\.label) == ["1a", "2"])
    }

    @Test func movingATurnFoundMakesTheListTheCircuitsTurns() throws {
        let editor = editor()
        let turn = editor.turns[0]
        editor.selected = turn.id
        editor.nudgeSelected(by: 3)
        #expect(editor.setByHand)
        #expect(editor.turns[0].apex == turn.apex + 3)
        #expect(!editor.turns[0].isAdded, "a moved corner is still the corner the laps find")
        let moved = editor.result(found: found).names[0]
        #expect(HandSetTurns.corner(for: moved, on: path)?.apexDistance == path.distances[turn.apex + 3])
    }

    @Test func onlyATurnTheDriverAddedIsRemoved() throws {
        let editor = editor()
        editor.remove(editor.turns[0].id)
        #expect(editor.turns.count == 2 && !editor.setByHand)
        let id = editor.addTurn(at: between)
        editor.remove(id)
        #expect(editor.turns.count == 2)
        #expect(editor.selected == nil)
    }

    @Test func eachChangeIsAStepOfTheSheetsUndo() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(undo: undo)
        func step(_ body: () -> Void) {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
        }
        let original = editor.turns.map(\.apex)
        step { editor.addTurn(at: between) }
        #expect(undo.undoActionName == "Add Turn")
        let added = try #require(editor.selected)
        step { editor.move(added, to: between + 4) }
        #expect(undo.undoActionName == "Move Turn")
        // A name typed meanwhile stays: it is the text field's to undo.
        editor.setLabel("Kink", of: added)
        undo.undo()
        #expect(editor.turns.first { $0.id == added }?.apex == between)
        #expect(editor.turns.first { $0.id == added }?.label == "Kink")
        undo.undo()
        #expect(editor.turns.map(\.apex) == original)
        #expect(!editor.setByHand, "undone back to names alone")
        undo.redo()
        #expect(editor.turns.count == 3 && editor.setByHand)
        #expect(undo.redoActionName == "Move Turn")
        editor.forgetUndo()
        #expect(!undo.canUndo && !undo.canRedo)
    }

    @Test func aDragIsOneStep() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(undo: undo)
        let turn = editor.turns[1]
        undo.beginUndoGrouping()
        for offset in 1...5 { editor.drag(turn.id, to: turn.apex - offset) }
        editor.endDrag()
        undo.endUndoGrouping()
        #expect(editor.turns[1].apex == turn.apex - 5)
        undo.undo()
        #expect(editor.turns[1].apex == turn.apex)
        #expect(!undo.canUndo)
    }

    @Test func reopenedTheTurnsSetAreTheList() throws {
        let first = editor()
        first.addTurn(at: between)
        let result = first.result(found: found)
        let again = editor(pinned: result.names, setByHand: true)
        #expect(again.setByHand)
        #expect(again.turns.map(\.label) == ["1", "1a", "2"])
        #expect(again.turns.map(\.isAdded) == [false, true, false])
        #expect(abs(again.turns[1].apex - between) <= 1)
        // Done without a change keeps the list as it was.
        #expect(again.result(found: found).names.map(\.label) == result.names.map(\.label))
        #expect(again.result(found: found).setByHand)
    }

    @Test func addTurnGoesHalfwayToTheNext() throws {
        let editor = editor()
        editor.selected = editor.turns[0].id
        let id = editor.addTurnAfterSelected()
        let added = try #require(editor.turns.first { $0.id == id })
        let expected = (path.distances[editor.turns[0].apex] + path.distances[editor.turns[2].apex]) / 2
        #expect(abs(editor.distance(of: added) - expected) <= path.step)
        // The reach of an added turn never runs into the turns either side.
        #expect(added.before <= HandSetTurns.defaultReachMeters && added.after <= HandSetTurns.defaultReachMeters)
    }

    @Test(arguments: [("3", "3a"), ("3a", "3b"), ("3A", "3B"), ("Carousel", ""), ("", "")])
    func aTurnAddedAfterAnotherIsNamedAfterIt(before: String, expected: String) {
        #expect(TurnEditor.suggestedLabel(after: before) == expected)
    }
}
