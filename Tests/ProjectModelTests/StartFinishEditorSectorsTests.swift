import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: the circuit's sectors changed in **Start/Finish and Sectors…**, and the gates that divide a lap.
@Suite("The circuit's sectors, in the sheet (#934)")
@MainActor
struct StartFinishEditorSectorsTests {
    static let line = StartFinishEditorCircuitTests.circuits
    static let elsewhere = StartFinishEditorCircuitTests.elsewhere
    static let first = LapLineSpec(latitude: 50.001, longitude: 6.001, headingDegrees: 10)
    static let second = LapLineSpec(latitude: 50.002, longitude: 6.002)

    func editor(
        _ timing: SessionTiming? = .circuit(line, sectors: SectorSpec()), sectors: SectorSpec = SectorSpec(),
        knows: Bool = true, choosing: SessionTiming.Source? = nil, undo: UndoManager? = nil
    ) -> StartFinishEditor {
        let editor = StartFinishEditor(
            timing: timing, hasFileLaps: true, circuit: (Self.line, nil), sectors: sectors, configuration: "Short",
            knowsCircuit: knows, choosing: choosing)
        undo?.groupsByEvent = false
        editor.undoManager = undo
        return editor
    }

    /// One step of the sheet's Undo.
    func step(_ undo: UndoManager, _ change: () -> Void) {
        undo.beginUndoGrouping()
        change()
        undo.endUndoGrouping()
    }

    /// The session's laps are not timed again for them, whatever times it.
    @Test func sectorsAloneLeaveTheTiming() {
        for timing in [SessionTiming.circuit(Self.line), .file(), .own(Self.elsewhere), nil] {
            let editor = editor(timing)
            #expect(editor.circuitEdit == nil && !editor.hasChanged)
            editor.setSectorCount(4)
            let four = SectorSpec(mode: .equalDistance, count: 4)
            #expect(editor.circuitEdit == .init(sectors: four) && editor.changedSectors == four)
            #expect(editor.hasChanged && !editor.changesTiming && editor.result == timing)
            #expect(editor.editName == "Change Sectors" && editor.movedConfiguration == "Short")
            editor.setSectorCount(3)
            #expect(editor.circuitEdit == nil && !editor.hasChanged, "as they are kept")
        }
    }

    @Test func withTheLineTheyAreOneChange() {
        let editor = editor()
        editor.place(Self.elsewhere)
        editor.setSectorCount(4)
        let four = SectorSpec(mode: .equalDistance, count: 4)
        #expect(editor.circuitEdit == .init(line: editor.line, sectors: four) && editor.changesTiming)
        #expect(editor.result == .circuit(editor.line ?? Self.line, configuration: "Short", sectors: four))
        #expect(editor.editName == "Change Start/Finish and Sectors")
        // A line of the session's own moves none of the circuit's; its sectors are the circuit's all the same.
        let own = self.editor(.own(Self.elsewhere))
        own.nudge(east: 5, north: 0)
        own.setSectorCount(4)
        #expect(own.circuitEdit == .init(sectors: four) && own.changesTiming)
        #expect(own.result?.source == .own && own.result?.sectors == four)
    }

    @Test func theyAreOnlyKeptForACircuitTheAppKnows() {
        let editor = editor(.own(Self.line), knows: false)
        editor.setSectorCount(4)
        editor.divide(by: .manual, proposed: [Self.first])
        editor.addGate(Self.first, at: 0)
        #expect(!editor.canChangeSectors && !editor.canAddGate && !editor.hasChanged && editor.sectors == SectorSpec())
    }

    @Test func theCountStaysWithinWhatALapCanBeDividedInto() {
        let editor = editor()
        editor.setSectorCount(0)
        #expect(editor.sectors.count == 1)
        editor.setSectorCount(40)
        #expect(editor.sectors.count == 12)
        let gates = (0..<11).map { Self.first.moved(east: Double($0) * 50, north: 0) }
        editor.divide(by: .manual, proposed: gates)
        #expect(editor.gates.count == 11 && !editor.canAddGate)
        editor.setSectorCount(2)
        editor.addGate(Self.second, at: 0)
        #expect(editor.gates == gates)
    }

    /// Gates begin where the sectors do, and stay through another choice.
    @Test func gatesBeginWhereTheSectorsAreAndAreKept() {
        let editor = editor()
        editor.divide(by: .manual, proposed: [Self.first, Self.second])
        #expect(editor.sectors == SectorSpec(mode: .manual, lines: [Self.first, Self.second]))
        editor.removeGate(at: 1)
        editor.divide(by: .cornerAware)
        #expect(editor.sectors == SectorSpec(mode: .cornerAware, count: 2) && editor.gates.isEmpty)
        editor.divide(by: .manual, proposed: [Self.elsewhere])
        #expect(editor.gates == [Self.first])
        editor.removeGate(at: 0)
        #expect(editor.sectors == SectorSpec(mode: .manual, lines: []) && editor.hasChanged)
    }

    @Test func aGateIsAddedMovedTurnedAndRemovedEachInOneStep() throws {
        let undo = UndoManager()
        let gates = SectorSpec(mode: .manual, lines: [Self.first])
        let editor = editor(sectors: gates, undo: undo)
        var late = Self.second
        late.ignoreFirstCrossings = 2
        step(undo) { editor.addGate(late, at: 0) }
        #expect(editor.gates == [Self.second, Self.first] && editor.selected == .gate(0))
        #expect(undo.undoActionName == "Add Gate")
        step(undo) { editor.nudge(editor.selected, east: 0, north: 110.54) }
        #expect(abs((editor.mark(.gate(0))?.latitude ?? 0) - 50.003) < 1e-9 && undo.undoActionName == "Move Gate")
        #expect(editor.gates[1] == Self.first && editor.line == Self.line)
        step(undo) { editor.turnGate(0, by: -20, from: 10) }
        #expect(editor.gates[0].headingDegrees == 350 && undo.undoActionName == "Turn Gate")
        step(undo) {
            editor.drag(.gate(1), to: Self.elsewhere)
            editor.drag(.gate(1), to: Self.second)
            editor.endDrag(name: "Move Gate")
        }
        #expect(editor.gates[1] == Self.second)
        undo.undo()
        #expect(editor.gates[1] == Self.first)
        undo.undo()
        undo.undo()
        #expect(editor.gates == [Self.second, Self.first] && editor.selected == .gate(0))
        undo.undo()
        #expect(editor.gates == [Self.first] && !editor.hasChanged)
        step(undo) { editor.removeGate(at: 0) }
        #expect(undo.undoActionName == "Remove Gate" && editor.selected == .line && editor.gates.isEmpty)
        // None of these is there.
        editor.nudge(.gate(3), east: 1, north: 1)
        editor.turnGate(3, by: 1, from: 0)
        editor.drag(.gate(3), to: Self.first)
        editor.removeGate(at: 3)
        #expect(editor.mark(.gate(3)) == nil && editor.gates.isEmpty)
    }

    /// The gate the arrow keys moved goes with Undo: they move the line then, and no other gate.
    @Test func whatTheArrowKeysMoveIsThere() {
        let undo = UndoManager()
        let editor = editor(sectors: SectorSpec(mode: .manual, lines: [Self.first]), undo: undo)
        step(undo) { editor.addGate(Self.second, at: 1) }
        #expect(editor.selected == .gate(1))
        undo.undo()
        #expect(editor.selected == .line && editor.mark(.line) == Self.line)
        editor.selected = .gate(0)
        step(undo) { editor.place(Self.elsewhere) }
        #expect(editor.selected == .line, "what was just placed")
        editor.selected = .gate(0)
        step(undo) { editor.divide(by: .equalDistance) }
        #expect(editor.selected == .line && editor.sectors.count == 2)
    }

    /// A click places the line where nothing times the laps, and a gate where they are divided by those.
    @Test func aClickOnTheTrackIsForWhatIsBeingPlaced() {
        for (timing, isTimed) in [(SessionTiming.file(), true), (.own(Self.elsewhere), true), (nil, false)] {
            let editor = editor(timing)
            #expect(!editor.clickAddsGate)
            editor.divide(by: .manual)
            #expect(editor.clickAddsGate == isTimed)
        }
    }

    /// Opened from the card on a session nothing times, with no line placed: the sectors alone can be changed.
    @Test func noLineIsNeededForSectors() {
        let editor = StartFinishEditor(
            timing: nil, hasFileLaps: false, circuit: nil, knowsCircuit: true, choosing: .circuit)
        editor.setSectorCount(2)
        #expect(editor.hasChanged && !editor.changesTiming && editor.result == nil)
        #expect(editor.circuitEdit == .init(sectors: SectorSpec(mode: .equalDistance, count: 2)))
    }

    /// Opened from the circuit's card on a session nothing times, with the circuit's line chosen: its sectors changed
    /// are no choice to time the session.
    @Test func sectorsChangedFromTheCardTimeNothing() {
        let editor = editor(nil, choosing: .circuit)
        #expect(editor.result != nil && !editor.hasChanged)
        editor.setSectorCount(4)
        #expect(editor.hasChanged && !editor.changesTiming && editor.editName == "Change Sectors")
    }

    /// The circuit's line, moved since it timed the session, brought back to where it was, with other sectors: the
    /// session is timed as it was, and split as the sheet says.
    @Test func aLineBroughtBackWithOtherSectorsSplitsTheSession() {
        let editor = StartFinishEditor(
            timing: .circuit(Self.line, sectors: SectorSpec(count: 2)), hasFileLaps: true,
            circuit: (LapLineSpec(latitude: 51, longitude: 7), nil), knowsCircuit: true)
        editor.choose(.own)
        editor.useOwnForCircuit()
        #expect(editor.result == editor.timing && editor.changesTiming, "its sectors are not read again unasked")
        let four = SectorSpec(mode: .equalDistance, count: 4)
        editor.setSectorCount(4)
        #expect(editor.circuitEdit == .init(line: Self.line, sectors: four))
        #expect(editor.changesTiming && editor.result == .circuit(Self.line, sectors: four))
    }

    /// A gate is known by its place in the list. With one more or fewer before it, it is not the one that was chosen.
    @Test func undoOfAGateLeavesNoOtherChosen() {
        let undo = UndoManager()
        let editor = editor(sectors: SectorSpec(mode: .manual, lines: [Self.line, Self.line]), undo: undo)
        step(undo) { editor.addGate(LapLineSpec(latitude: 50, longitude: 6), at: 1) }
        #expect(editor.selected == .gate(1))
        undo.undo()
        #expect(editor.selected == .line && editor.gates.count == 2)
        undo.redo()
        #expect(editor.selected == .line && editor.gates.count == 3)
        editor.selected = .gate(2)
        step(undo) { editor.nudge(.gate(2), east: 1, north: 0) }
        undo.undo()
        #expect(editor.selected == .gate(2), "moved back, it is the same one")
    }
}
