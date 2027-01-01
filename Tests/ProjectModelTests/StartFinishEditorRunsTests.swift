import Foundation
import Testing

@testable import ProjectModel

/// A session timed in runs in **Start/Finish and Sectors…** (#1021): both lines placed and moved, each a step of the
/// sheet's Undo, and what Done makes of it.
@Suite("A session in runs, edited (#1021)")
@MainActor
struct StartFinishEditorRunsTests {
    static let circuits = StartFinishEditorTests.circuits
    static let start = LapLineSpec(latitude: 47, longitude: 8, headingDegrees: 90, halfWidthMeters: 12)
    static let finish = LapLineSpec(latitude: 47.001, longitude: 8.002, headingDegrees: 0)
    static let lines = RunLines(start: start, finish: finish)
    static let others = RunLines(
        start: LapLineSpec(latitude: 47.0005, longitude: 8), finish: LapLineSpec(latitude: 47.002, longitude: 8))

    func editor(
        _ timing: SessionTiming? = nil, hasFileLaps: Bool = false, line: LapLineSpec? = nil, knowsCircuit: Bool = false,
        choosing: SessionTiming.Source? = nil, runs: RunLines? = nil, fileRuns: RunLines? = nil,
        undo: UndoManager? = nil
    ) -> StartFinishEditor {
        let editor = StartFinishEditor(
            timing: timing, hasFileLaps: hasFileLaps, circuit: line.map { ($0, nil) }, knowsCircuit: knowsCircuit,
            choosing: choosing, runs: runs, fileRuns: fileRuns)
        editor.undoManager = undo
        return editor
    }

    // MARK: - What it opens on

    @Test func itOpensOnWhatTheSessionHas() {
        let runs = editor(runs: Self.lines, fileRuns: Self.others)
        #expect(runs.isInRuns && runs.runLines == Self.lines && !runs.hasChanged)
        #expect(runs.line == Self.start && runs.mark(.finish) == Self.finish)
        let laps = editor(.file(), hasFileLaps: true)
        #expect(!laps.isInRuns && laps.runLines == nil && laps.mark(.finish) == nil && !laps.hasChanged)
    }

    /// A file that recorded a start and a finish says nothing of a session that something times: as it opens, Done has
    /// nothing to do. One that nothing has timed yet opens in runs between them.
    @Test func aFilesOwnGatesAreForOneNothingHasTimed() {
        let inLaps = editor(.circuit(Self.circuits), line: Self.circuits, fileRuns: Self.lines)
        #expect(!inLaps.isInRuns && !inLaps.hasChanged && inLaps.choice == .circuit)
        let untimed = editor(fileRuns: Self.lines)
        #expect(untimed.isInRuns && untimed.runLines == Self.lines && untimed.editName == "Time in Runs")
        // Opened from the circuit's card, for its line.
        #expect(!editor(line: Self.circuits, choosing: .circuit, fileRuns: Self.lines).isInRuns)
    }

    /// The start and the finish in one place are a loop, and the sheet says so rather than let it look like a mistake.
    @Test func oneLineForBothIsSaidToBeALoop() {
        func words(_ finish: LapLineSpec) -> Bool {
            editor(runs: RunLines(start: Self.start, finish: finish)).runsInWords.contains("loop")
        }
        #expect(words(Self.start) && words(Self.start.moved(east: 3, north: 0)))
        var (back, unsaid) = (Self.start, Self.start)
        (back.headingDegrees, unsaid.headingDegrees) = (270, nil)
        #expect(words(unsaid) && !words(back), "Crossed the other way, it is out and back")
        #expect(!words(Self.start.moved(east: 20, north: 0)) && !words(Self.finish))
        #expect(!editor(.file(), hasFileLaps: true).runsInWords.contains("loop"))
        // Their names on the map are not written over each other.
        let loop = editor(runs: RunLines(start: Self.start, finish: Self.start))
        #expect(loop.nameOnMap(of: .line) == "Start and Finish" && loop.nameOnMap(of: .finish) == nil)
        let apart = editor(runs: Self.lines)
        #expect(apart.nameOnMap(of: .line) == "Start" && apart.nameOnMap(of: .finish) == "Finish")
        #expect(editor(.own(Self.start)).nameOnMap(of: .line) == nil)
    }

    /// The start clicked while there is no finish is where the car comes back to. With both there, a click moves nothing.
    @Test func aClickOnTheOnlyLineMakesALoop() {
        let editor = editor(.file(), hasFileLaps: true)
        editor.click(on: .line)
        editor.time(inRuns: true)
        editor.click(on: .line)
        #expect(editor.runLines == nil && editor.line == nil, "Nothing there to click")
        editor.place(Self.start, as: .line)
        editor.click(on: .line)
        #expect(editor.runLines == RunLines(start: Self.start, finish: Self.start) && editor.selected == .finish)
        #expect(editor.runLines?.isLoop == true)
        editor.place(Self.finish, as: .finish)
        let changes = editor.changes
        editor.click(on: .line)
        #expect(editor.changes == changes && editor.selected == .line && editor.runLines?.isLoop == false)
    }

    /// The finish placed first and then the start: that one undone, the arrow keys move the finish, which is there.
    @Test func theArrowKeysMoveALineThereIs() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        let editor = editor(.file(), hasFileLaps: true, undo: undo)
        step { editor.time(inRuns: true) }
        step { editor.place(Self.finish, as: .finish) }
        step { editor.place(Self.start, as: .line) }
        #expect(editor.selected == .line)
        undo.undo()
        #expect(editor.line == nil && editor.mark(.finish) == Self.finish && editor.selected == .finish)
        undo.undo()
        #expect(editor.mark(.finish) == nil && editor.selected == .line)
    }

    // MARK: - Runs or laps

    @Test func runsBeginBetweenTheSuggestedLinesInOneStep() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(.file(), hasFileLaps: true, undo: undo)
        undo.beginUndoGrouping()
        editor.time(inRuns: true, suggested: Self.lines)
        undo.endUndoGrouping()
        #expect(editor.runLines == Self.lines && editor.has(Self.lines) && editor.editName == "Time in Runs")
        #expect(editor.result == nil && editor.changesTiming && undo.undoActionName == "Time in Runs")
        undo.undo()
        #expect(!editor.isInRuns && !editor.hasChanged && editor.result == .file())
    }

    /// Lines moved are still there when laps were looked at meanwhile.
    @Test func movedLinesAreKeptWhileLapsAreLookedAt() {
        let editor = editor(.file(), hasFileLaps: true)
        editor.time(inRuns: true, suggested: Self.lines)
        editor.nudge(.finish, east: 5, north: 0)
        let moved = editor.runLines
        editor.time(inRuns: false)
        #expect(!editor.hasChanged)
        editor.time(inRuns: true, suggested: Self.lines)
        #expect(editor.runLines == moved && !editor.has(Self.lines))
    }

    /// Back in laps: the file's, else by the circuit's line, else whatever the driver chooses; until then there is
    /// nothing to keep.
    @Test func lapsBeginWithWhatThereIs() {
        let file = editor(hasFileLaps: true, line: Self.circuits, runs: Self.lines)
        file.time(inRuns: false)
        #expect(
            file.choice == .file && file.changesTiming && file.result == .file(sectors: SectorSpec())
                && file.editName == "Time in Laps")
        let circuit = editor(line: Self.circuits, runs: Self.lines)
        circuit.time(inRuns: false)
        #expect(circuit.choice == .circuit && circuit.result?.line == Self.circuits)
        let nothing = editor(runs: Self.lines)
        nothing.time(inRuns: false)
        #expect(nothing.choice == nil && nothing.changesTiming && nothing.result == nil)
        // A line of its own begins where the start was.
        nothing.choose(.own, proposed: Self.circuits)
        #expect(nothing.result == .own(Self.start, sectors: SectorSpec()) && nothing.editName == "Time in Laps")
        // And one nothing timed stays that way.
        let untimed = editor(hasFileLaps: true)
        untimed.time(inRuns: true)
        untimed.time(inRuns: false)
        #expect(untimed.choice == nil && !untimed.hasChanged)
    }

    /// The circuit is not touched from a session in runs, whatever was done to it while in laps.
    @Test func runsLeaveTheCircuitAlone() {
        let editor = editor(.circuit(Self.circuits), line: Self.circuits, knowsCircuit: true)
        editor.setSectorCount(5)
        editor.nudge(east: 10, north: 0)
        #expect(editor.circuitEdit != nil)
        editor.time(inRuns: true, suggested: Self.lines)
        #expect(editor.circuitEdit == nil && !editor.canChangeSectors && editor.sectors == SectorSpec())
        #expect(editor.whereLineIsNow == nil && editor.wordsBeforePlacing == nil && !editor.canUseOwnForCircuit)
        editor.time(inRuns: false)
        #expect(editor.circuitEdit?.line != nil && editor.circuitEdit?.sectors?.count == 5)
    }

    // MARK: - The two lines

    @Test func aClickPlacesTheStartThenTheFinishThenTheOneChosen() {
        let editor = editor()
        editor.time(inRuns: true)
        #expect(editor.runLines == nil && editor.nextPlaced == .line)
        editor.place(Self.start, as: editor.nextPlaced)
        #expect(editor.runLines == nil && editor.nextPlaced == .finish)
        editor.place(Self.finish, as: editor.nextPlaced)
        #expect(editor.runLines == Self.lines && editor.selected == .finish)
        // As wide as it was.
        editor.selected = .line
        editor.place(Self.others.start, as: editor.nextPlaced)
        #expect(editor.runLines?.start.halfWidthMeters == 12 && editor.runLines?.start.latitude == 47.0005)
        #expect(editor.runLines?.finish == Self.finish)
    }

    @Test func eachLineIsMovedAndTurnedByItsName() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(runs: Self.lines, undo: undo)
        func step(_ name: String, _ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
            #expect(undo.undoActionName == name)
        }
        step("Move Start") { editor.nudge(.line, east: 1, north: 0) }
        #expect(editor.runLines?.finish == Self.finish && editor.editName == "Change Start and Finish")
        step("Move Finish") { editor.nudge(.finish, east: 0, north: 1) }
        step("Turn Finish") { editor.turn(.finish, by: 5, from: 0) }
        step("Turn Start") { editor.turn(.line, by: 5, from: 0) }
        step("Move Finish") {
            editor.drag(.finish, to: Self.others.finish)
            editor.drag(.finish, to: Self.finish)
            editor.endDrag(name: "Move \(editor.title(of: .finish))")
        }
        step("Suggest Start and Finish") { editor.place(Self.others) }
        #expect(editor.runLines == Self.others)
        while undo.canUndo { undo.undo() }
        #expect(!editor.hasChanged && editor.runLines == Self.lines)
    }

    /// The finish is not there to be moved once the session is in laps.
    @Test func nothingIsChosenThatIsNotThere() {
        let editor = editor(hasFileLaps: true, runs: Self.lines)
        editor.selected = .finish
        editor.time(inRuns: false)
        #expect(editor.selected == .line && editor.mark(.finish) == nil)
    }

    // MARK: - The picture of the place touched last

    @Test func thePictureIsOfTheFinishOnceItIsTouched() {
        let before = SheetMarks(position: 1, line: Self.start, finish: Self.finish)
        let moved = SheetMarks(position: 1, line: Self.start, finish: Self.others.finish)
        #expect(moved.place(since: before, showing: .dot) == .mark(.finish))
        #expect(SheetMarks(position: 1, line: Self.start).place(since: before, showing: .mark(.finish)) == .dot)
    }
}
