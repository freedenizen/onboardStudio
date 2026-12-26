import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: the circuit's line placed and moved in **Start/Finish and Sectors…**. The choice says whose line is on the
/// map, and so whose is moved.
@Suite("The circuit's line, moved in the sheet (#934)")
@MainActor
struct StartFinishEditorCircuitTests {
    static let circuits = LapLineSpec(latitude: 50, longitude: 6, headingDegrees: 90)
    static let elsewhere = LapLineSpec(latitude: 50.01, longitude: 6.01, headingDegrees: 180)
    static let gates = SectorSpec(mode: .cornerAware, count: 4)

    func editor(
        _ timing: SessionTiming?, line: LapLineSpec? = circuits, whose: String? = nil, configuration: String? = nil,
        knows: Bool = true, choosing: SessionTiming.Source? = nil, first: StartFinishEditor.FirstLine = .standard,
        undo: UndoManager? = nil
    ) -> StartFinishEditor {
        let editor = StartFinishEditor(
            timing: timing, hasFileLaps: true, circuit: line.map { ($0, whose) }, sectors: Self.gates,
            configuration: configuration, knowsCircuit: knows, choosing: choosing, firstLine: first)
        editor.undoManager = undo
        return editor
    }

    @Test func withTheCircuitsLineChosenEveryMoveIsOfTheCircuits() throws {
        let moves: [(StartFinishEditor) -> Void] = [
            { $0.place(Self.elsewhere) }, { $0.nudge(east: 5, north: 0) }, { $0.turn(by: 5, from: 90) },
            { $0.set(Self.elsewhere, name: "Change Start/Finish") }, { $0.drag(to: Self.elsewhere) },
            { $0.placeSuggested(Self.elsewhere, asked: $0.changes, isTyping: false) },
        ]
        for move in moves {
            let editor = editor(.circuit(Self.circuits))
            #expect(editor.circuitMove == nil && !editor.hasChanged)
            move(editor)
            let line = try #require(editor.circuitMove)
            #expect(editor.choice == .circuit && editor.hasChanged && editor.line == line)
            #expect(editor.result == .circuit(line, sectors: Self.gates))
            #expect(editor.editName == "Change Start/Finish")
        }
        // With a line of its own, this session's alone.
        let own = editor(.own(Self.elsewhere))
        own.nudge(east: 5, north: 0)
        #expect(own.choice == .own && own.circuitMove == nil && own.hasChanged)
    }

    @Test func aMoveIsUndoneInTheSheetAndMovedBackIsNoMove() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(.circuit(Self.circuits), undo: undo)
        undo.beginUndoGrouping()
        editor.place(Self.elsewhere)
        undo.endUndoGrouping()
        undo.undo()
        #expect(editor.circuitMove == nil && !editor.hasChanged && editor.line == Self.circuits)
        undo.redo()
        #expect(editor.circuitMove == Self.elsewhere)
        let back = self.editor(.circuit(Self.circuits, sectors: Self.gates))
        back.place(Self.elsewhere)
        back.place(Self.circuits)
        #expect(back.circuitMove == nil && !back.hasChanged)
    }

    /// Who moves the circuit's line and then reads that others change can keep the place for this session.
    @Test func aLineOfItsOwnKeepsThePlaceAndLeavesTheCircuits() {
        let editor = editor(.circuit(Self.circuits))
        editor.place(Self.elsewhere)
        editor.choose(.own)
        #expect(editor.line == Self.elsewhere && editor.circuitMove == nil)
        #expect(editor.result == .own(Self.elsewhere, sectors: Self.gates))
    }

    @Test func itsOwnLineCanBeTheCircuits() {
        let editor = editor(.own(Self.elsewhere.leavingOut(2)))
        #expect(editor.canUseOwnForCircuit)
        editor.useOwnForCircuit()
        #expect(editor.choice == .circuit && editor.circuitMove == Self.elsewhere.leavingOut(2))
        #expect(editor.result?.source == .circuit && !editor.canUseOwnForCircuit)
        // Not where it is that line already, nor at a place the app does not know.
        #expect(!self.editor(.own(Self.circuits.leavingOut(1))).canUseOwnForCircuit)
        let nowhere = self.editor(.own(Self.elsewhere), line: nil, knows: false)
        nowhere.useOwnForCircuit()
        #expect(!nowhere.canUseOwnForCircuit && nowhere.choice == .own)
    }

    /// A circuit with no line yet can be given one, at the dot or where the session's own is.
    @Test func aKnownCircuitCanBeGivenItsFirstLine() {
        let first = editor(.file(), line: nil)
        #expect(first.canChoose(.circuit) && first.circuitLine == nil)
        first.choose(.circuit, proposed: Self.elsewhere)
        #expect(first.circuitMove == Self.elsewhere && !first.givesConfigurationItsLine)
        let own = editor(.own(Self.elsewhere), line: nil)
        own.choose(.circuit, proposed: Self.circuits)
        #expect(own.circuitMove == Self.elsewhere)
        #expect(!editor(.file(), line: nil, knows: false).canChoose(.circuit))
    }

    // MARK: - A line that has moved since

    /// It is moved from where it is on the map, and there is then no line of now to take. Undo has the offer back.
    @Test func movedFromTheLineThatTimedItTheSwitchGoes() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(.circuit(Self.circuits), line: Self.elsewhere, undo: undo)
        #expect(editor.offersLineNow && editor.line == Self.circuits)
        undo.beginUndoGrouping()
        editor.nudge(east: 3, north: 0)
        undo.endUndoGrouping()
        #expect(!editor.offersLineNow && editor.circuitMove != nil)
        undo.undo()
        #expect(editor.offersLineNow && editor.circuitMove == nil && !editor.hasChanged)
        // Moved to where the circuit's is now, it moves nothing and catches the session up.
        undo.beginUndoGrouping()
        editor.place(Self.elsewhere)
        undo.endUndoGrouping()
        #expect(editor.circuitMove == nil && editor.hasChanged)
        #expect(editor.result == .circuit(Self.elsewhere, sectors: Self.gates))
    }

    // MARK: - Configurations

    @Test func aConfigurationWithoutALineIsGivenOne() {
        let editor = editor(.circuit(Self.circuits), configuration: "Club")
        #expect(!editor.givesConfigurationItsLine)
        editor.place(Self.elsewhere)
        #expect(editor.givesConfigurationItsLine && editor.movedConfiguration == "Club")
        #expect(editor.result == .circuit(Self.elsewhere, configuration: "Club", sectors: Self.gates))
        let its = self.editor(
            .circuit(Self.circuits, configuration: "Club"), whose: "Club", configuration: "Club")
        its.place(Self.elsewhere)
        #expect(!its.givesConfigurationItsLine && its.movedConfiguration == "Club")
    }

    // MARK: - First crossings, which are the session's

    @Test func leavingOutCrossingsIsOfThisSessionAlone() {
        let editor = editor(.circuit(Self.circuits, sectors: Self.gates))
        editor.set(Self.circuits.leavingOut(2), name: "Change Start/Finish")
        #expect(editor.choice == .circuit && editor.circuitMove == nil && editor.hasChanged)
        #expect(editor.result == .circuit(Self.circuits.leavingOut(2), sectors: Self.gates))
        // They stay with it when the line is moved, or the circuit's of now is taken.
        editor.nudge(east: 0, north: 4)
        #expect(editor.circuitMove?.ignoreFirstCrossings == 2)
        let behind = self.editor(.circuit(Self.circuits.leavingOut(3)), line: Self.elsewhere.leavingOut(1))
        // Another count moves no line, also where the circuit has another by now.
        behind.set(Self.circuits.leavingOut(4), name: "Change Start/Finish")
        #expect(behind.circuitMove == nil && behind.offersLineNow && behind.line == Self.circuits.leavingOut(4))
        behind.set(Self.circuits.leavingOut(3), name: "Change Start/Finish")
        behind.takeLineNow(true)
        #expect(behind.line == Self.elsewhere.leavingOut(3))
        // A count is no other line.
        #expect(self.editor(.circuit(Self.circuits.leavingOut(3))).otherLine == nil)
        // One timed by the circuit's line for the first time starts from the count kept with it.
        let file = self.editor(.file(), line: Self.circuits.leavingOut(1))
        file.choose(.circuit)
        #expect(file.line == Self.circuits.leavingOut(1) && file.circuitMove == nil)
        let kept = Self.elsewhere.leavingOut(4).forCircuit(inPlaceOf: Self.circuits.leavingOut(1))
        #expect(kept == Self.elsewhere.leavingOut(1))
        #expect(Self.elsewhere.leavingOut(4).forCircuit(inPlaceOf: nil) == Self.elsewhere)
    }

    // MARK: - Opened from the circuit's card

    /// The circuit's line is on the map, and the session it is shown on stays as it was until something is done.
    @Test func openedForTheCircuitNothingHasChangedYet() {
        let editor = editor(.file(), choosing: .circuit)
        #expect(editor.choice == .circuit && editor.line == Self.circuits && !editor.hasChanged)
        editor.place(Self.elsewhere)
        #expect(editor.hasChanged && editor.circuitMove == Self.elsewhere)
    }

    // MARK: - A first line

    /// Placed while the file's laps, or nothing, time the session: whose it is, is said in one place.
    @Test func aFirstLineIsWhoseItIsSaidToBe() {
        typealias First = StartFinishEditor.FirstLine
        func choice(_ timing: SessionTiming?, _ line: LapLineSpec?, _ first: First, knows: Bool = true)
            -> SessionTiming.Source?
        {
            let editor = editor(timing, line: line, knows: knows, first: first)
            editor.place(Self.elsewhere)
            return editor.choice
        }
        for timing: SessionTiming? in [nil, .file()] {
            #expect(choice(timing, Self.circuits, .session) == .own && choice(timing, nil, .session) == .own)
            #expect(choice(timing, Self.circuits, .circuit) == .circuit && choice(timing, nil, .circuit) == .circuit)
            #expect(choice(timing, Self.circuits, .circuitWithoutOne) == .own)
            #expect(choice(timing, nil, .circuitWithoutOne) == .circuit)
            for first in First.allCases { #expect(choice(timing, nil, first, knows: false) == .own) }
        }
        // A click has the circuit's line be the first there is (the user's choice), and leaves one that is kept.
        #expect(First.standard == .circuitWithoutOne)
        // Whose line is on the map already says it.
        for first in First.allCases {
            #expect(choice(.circuit(Self.circuits), Self.circuits, first) == .circuit)
            #expect(choice(.own(Self.circuits), nil, first) == .own)
        }
    }

    /// A configuration that goes by the usual layout's line has none kept, so the first click gives it one.
    @Test func aFirstLineIsTheConfigurationsWhereItHasNoneOfItsOwn() {
        for timing: SessionTiming? in [nil, .file()] {
            let without = editor(timing, configuration: "Short")
            without.place(Self.elsewhere)
            #expect(without.choice == .circuit && without.givesConfigurationItsLine)
            #expect(without.movedConfiguration == "Short" && without.circuitMove != nil)
            let with = editor(timing, whose: "Short", configuration: "Short")
            with.place(Self.elsewhere)
            #expect(with.choice == .own && with.circuitMove == nil)
        }
    }

    @Test func whoseALineWillBeIsSaidBeforeItIsPlaced() {
        #expect(
            editor(.file(), line: nil).wordsBeforePlacing
                == "The circuit has no line yet. The first one placed is the circuit's.")
        #expect(
            editor(nil, line: nil, configuration: "Short").wordsBeforePlacing
                == "Short has no line yet. The first one placed is Short's.")
        #expect(
            editor(nil, configuration: "Short").wordsBeforePlacing
                == "Short has no line of its own yet and goes by the usual layout's. One placed here is Short's.")
        #expect(
            editor(.file()).wordsBeforePlacing
                == "A line placed here is this session's alone. The circuit's stays where it is.")
        #expect(
            editor(nil, line: nil, knows: false).wordsBeforePlacing
                == "The app does not know this circuit, so a line placed here is this session's alone.")
        // Once there is one, the choice says it.
        #expect(editor(.circuit(Self.circuits)).wordsBeforePlacing == nil)
        let placed = editor(.file())
        placed.place(Self.elsewhere)
        #expect(placed.wordsBeforePlacing == nil)
    }
}
