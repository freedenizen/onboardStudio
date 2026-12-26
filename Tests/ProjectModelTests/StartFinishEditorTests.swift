import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: what **Start/Finish and Sectors…** edits — what times one session, and the line of its own — every
/// change a step of the sheet's Undo, and what is said of the laps.
@Suite("What times a session, edited (#934)")
@MainActor
struct StartFinishEditorTests {
    static let circuits = LapLineSpec(latitude: 50, longitude: 6, headingDegrees: 90, ignoreFirstCrossings: 1)
    static let elsewhere = LapLineSpec(latitude: 50.01, longitude: 6.01, headingDegrees: 180, halfWidthMeters: 12)
    static let gates = SectorSpec(mode: .manual, lines: [elsewhere])

    func editor(
        _ timing: SessionTiming?, hasFileLaps: Bool = true, line: LapLineSpec? = circuits,
        configuration: String? = nil, undo: UndoManager? = nil
    ) -> StartFinishEditor {
        let editor = StartFinishEditor(
            timing: timing, hasFileLaps: hasFileLaps, circuit: line.map { ($0, configuration) }, sectors: Self.gates)
        editor.undoManager = undo
        return editor
    }

    // MARK: - What it begins with

    @Test func leftAsItWasNothingChangesNotItsSectorsEither() {
        for timing: SessionTiming in [.file(), .circuit(Self.circuits), .own(Self.elsewhere)] {
            let editor = editor(timing)
            #expect(editor.choice == timing.source && !editor.hasChanged && editor.result == timing)
        }
        // Chosen and chosen back, too.
        let editor = editor(.file())
        editor.choose(.circuit)
        #expect(editor.hasChanged)
        editor.choose(.file)
        #expect(!editor.hasChanged && editor.result == .file(), "not the circuit's gates")
    }

    @Test func aSessionNothingTimesBeginsWithWhatThereIs() {
        #expect(editor(nil).choice == .file)
        let byCircuit = editor(nil, hasFileLaps: false, configuration: "Club")
        #expect(byCircuit.choice == .circuit && byCircuit.hasChanged)
        #expect(byCircuit.result == .circuit(Self.circuits, configuration: "Club", sectors: Self.gates))
        let nothing = editor(nil, hasFileLaps: false, line: nil)
        #expect(nothing.choice == nil && nothing.line == nil && nothing.result == nil)
        #expect(!nothing.canChoose(.file) && !nothing.canChoose(.circuit) && nothing.canChoose(.own))
        nothing.choose(.circuit)
        #expect(nothing.choice == nil)
    }

    /// The library may have the line elsewhere now, or none: the session was still timed by one.
    @Test func aSessionBehindItsCircuitSaysSoAndIsTimedByTheLineNow() {
        let moved = editor(.circuit(Self.elsewhere))
        #expect(moved.circuitLineHasMoved && moved.hasChanged && moved.line == Self.circuits)
        let gone = editor(.circuit(Self.elsewhere, configuration: "Club"), line: nil)
        #expect(!gone.circuitLineHasMoved && !gone.hasChanged && gone.line == Self.elsewhere)
        #expect(!editor(.circuit(Self.circuits)).circuitLineHasMoved)
    }

    // MARK: - A line of its own

    @Test func aLinePlacedIsTheSessionsOwnAndAsWideAsItWas() throws {
        let editor = editor(.circuit(Self.circuits))
        editor.place(Self.elsewhere)
        let line = try #require(editor.line)
        #expect(editor.choice == .own && line.latitude == 50.01 && line.headingDegrees == 180)
        #expect(line.halfWidthMeters == 25 && line.ignoreFirstCrossings == 1)
        #expect(editor.circuitLine == Self.circuits)
        #expect(editor.result == .own(line, sectors: Self.gates))
        // The first of a session with none is as wide as it comes.
        let first = self.editor(.file())
        first.place(Self.elsewhere)
        #expect(first.line == Self.elsewhere)
    }

    @Test func chosenItBeginsWhereTheLineInForceIs() {
        let fromCircuit = editor(.circuit(Self.circuits))
        fromCircuit.choose(.own, proposed: Self.elsewhere)
        #expect(fromCircuit.line == Self.circuits && fromCircuit.hasChanged)
        let fromFile = editor(.file())
        fromFile.choose(.own, proposed: Self.elsewhere)
        #expect(fromFile.line == Self.elsewhere)
        // And is there again after another choice.
        fromFile.choose(.circuit)
        fromFile.choose(.own)
        #expect(fromFile.line == Self.elsewhere)
    }

    @Test func theArrowKeysMoveItByMetresAndItTurns() throws {
        let editor = editor(.own(LapLineSpec(latitude: 60, longitude: 6)))
        editor.nudge(east: 10, north: 0)
        editor.nudge(east: 0, north: -10)
        let line = try #require(editor.line)
        // A degree of longitude is half as long at 60° north.
        #expect(abs((line.longitude - 6) * 111_320 * 0.5 - 10) < 0.01)
        #expect(abs((line.latitude - 60) * 110_540 + 10) < 0.01)
        editor.turn(by: 20, from: 350)
        #expect(editor.line?.headingDegrees == 10)
        editor.turn(by: -20, from: 350)
        #expect(editor.line?.headingDegrees == 350)
        // With no line there is nothing to move.
        let none = self.editor(.file())
        none.nudge(east: 1, north: 0)
        none.turn(by: 5, from: 0)
        #expect(!none.hasChanged)
    }

    // MARK: - Undo

    @Test func everyChangeIsAStepAndADragIsOne() {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let editor = editor(.circuit(Self.circuits), undo: undo)
        func step(_ body: () -> Void) {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
        }
        step { editor.choose(.file) }
        #expect(undo.undoActionName == "Change Lap Timing" && editor.editName == "Change Lap Timing")
        step { editor.place(Self.elsewhere) }
        #expect(undo.undoActionName == "Place Start/Finish" && editor.editName == "Change Start/Finish")
        let placed = editor.line
        step {
            for _ in 0..<5 {
                guard var line = editor.line else { return }
                line.latitude += 0.001
                editor.drag(to: line)
            }
            editor.endDrag(name: "Move Start/Finish")
        }
        #expect(undo.undoActionName == "Move Start/Finish" && editor.line != placed)
        let dragged = editor.line
        undo.undo()
        #expect(editor.line == placed)
        undo.redo()
        #expect(editor.line == dragged)
        undo.undo()
        undo.undo()
        #expect(editor.choice == .file)
        undo.undo()
        #expect(editor.choice == .circuit && !editor.hasChanged && !undo.canUndo)
        // Nothing dragged and nothing changed is no step.
        editor.endDrag(name: "Move Start/Finish")
        editor.choose(.circuit)
        #expect(!undo.canUndo)
        undo.redo()
        editor.forgetUndo()
        #expect(!undo.canUndo && !undo.canRedo)
    }

    // MARK: - What is said

    @Test func theLapsAreSaidAsTheyAreAndAsTheyWouldBe() {
        let (old, new) = (TimedLaps(count: 17, best: 119), TimedLaps(count: 18, best: 118.4))
        #expect(new.words == "18 laps, best 1:58.40" && TimedLaps().words == "No whole laps")
        #expect(TimedLaps(count: 1).words == "1 lap")
        #expect(old.words(changingTo: new) == "17 → 18 laps, best 1:59.00 → 1:58.40")
        #expect(old.words(changingTo: old) == "17 laps, best 1:59.00 as before")
        #expect(TimedLaps().words(changingTo: new) == "No whole laps → 18 laps, best 1:58.40")
        #expect(old.words(changingTo: TimedLaps()) == "17 laps, best 1:59.00 → no whole laps")
    }

    @Test func whatTimedTheLapsIsSpeltOut() {
        #expect(SessionTiming.file().words(circuit: "Sonoma") == "The file's laps")
        #expect(SessionTiming.own(Self.circuits).words(circuit: "Sonoma") == "A line of its own")
        let club = SessionTiming.circuit(Self.circuits, configuration: "Club Course")
        #expect(club.words(circuit: "Sonoma") == "The circuit's line (Sonoma — Club Course)")
        #expect(SessionTiming.circuit(Self.circuits).words(circuit: "Sonoma") == "The circuit's line (Sonoma)")
    }

    @Test func theSectorsAreSaidInAFewWords() {
        #expect(SectorSpec().words == "3, of equal length")
        #expect(SectorSpec(mode: .cornerAware, count: 4).words == "4, divided on the straights")
        #expect(Self.gates.words == "2, by a gate")
        #expect(SectorSpec(mode: .manual).words == "None" && SectorSpec(count: 1).words == "None")
    }

    // MARK: - On the entry

    static func entry(_ seconds: [Double], timing: SessionTiming? = nil) -> LogbookEntry {
        var entry = LogbookMappingsTests.entry("a", car: "Red")
        entry.laps = seconds.enumerated().map {
            LogbookEntry.LapRecord(number: $0.offset + 1, seconds: $0.element, isComplete: true)
        }
        entry.bestLap = seconds.min()
        entry.lapTiming = timing
        return entry
    }

    /// What was read of a session is read again when it is timed another way, and by Undo, and not when it was
    /// only noted what always timed it.
    @Test func aSessionTimedAnotherWayIsReachedAndOneOnlyNotedIsNot() {
        var entry = Self.entry([60, 61])
        var readings = LogbookReadings()
        func isReached() -> Bool { readings.reached(in: [entry], by: LogbookMappings()) == [entry.id] }
        #expect(!isReached())
        entry.lapTiming = .circuit(Self.circuits)
        #expect(!isReached(), "noted")
        entry.lapTiming = .own(Self.elsewhere)
        #expect(isReached() && !isReached(), "once")
        // Back to a build's entry with nothing noted, and other laps.
        entry = LogbookEntry.with(entry, timing: nil, laps: Self.entry([59]).laps)
        #expect(isReached())
        entry.lapTiming = .file(sectors: SectorSpec())
        #expect(!isReached())
        entry.lapTiming = .file(sectors: Self.gates)
        #expect(isReached(), "split otherwise")
    }

    /// A field committed by a window that took hold of the session before it was timed another way.
    @Test func anEditFromBeforeKeepsWhatWasReadSince() {
        let held = Self.entry([60, 61], timing: .file())
        var latest = LogbookEntry.with(held, timing: .own(Self.elsewhere), laps: Self.entry([59, 58, 62]).laps)
        latest.bestLap = 58
        latest.lapMarks = [LapMark(time: 1, reason: .other)]
        var edited = held
        edited.notes = "Windy"
        let kept = edited.keepingReading(of: latest)
        #expect(kept.notes == "Windy" && kept.lapTiming == latest.lapTiming && kept.laps == latest.laps)
        #expect(kept.bestLap == 58 && kept.lapMarks == latest.lapMarks)
        #expect(held.keepingReading(of: held) == held)
    }

    /// Undo of an edit from before a session of an earlier build was noted does not take the note away; Undo of
    /// timing it another way takes that back.
    @Test func undoKeepsWhatWasOnlyNoted() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "noted-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let before = Self.entry([60, 61])
        var after = before
        after.notes = "Windy"
        let edit = LogbookChange(
            from: .init(entries: [before], days: [], cars: []), to: .init(entries: [after], days: [], cars: []))
        for (timing, laps, kept) in [
            (SessionTiming.circuit(Self.circuits), after.laps, SessionTiming?.some(.circuit(Self.circuits))),
            (.own(Self.elsewhere), Self.entry([59]).laps, nil),
        ] {
            try logbook.save(LogbookEntry.with(after, timing: timing, laps: laps))
            try logbook.apply(edit.reversed)
            let now = try #require(logbook.entry(id: before.id))
            #expect(now.notes == before.notes && now.laps == before.laps && now.lapTiming == kept)
        }
    }

    @Test func timedAnotherWayItForgetsTheLapItWasCoachedOn() {
        var old = Self.entry([60, 61], timing: .file())
        old.coaching = CoachingSettings(dataInputID: InputID(old.id), lap: 2, reference: .lap(1))
        let same = old.takingLaps(from: old)
        #expect(same.coaching?.lap == 2 && same.coaching?.reference == .lap(1))
        let new = LogbookEntry.with(old, timing: .own(Self.elsewhere), laps: Self.entry([59]).laps)
        let taken = old.takingLaps(from: new)
        #expect(taken.coaching?.lap == nil && taken.coaching?.reference == .sessionBest)
        old.coaching?.reference = .fastestRolling
        #expect(old.takingLaps(from: new).coaching?.reference == .fastestRolling)
    }

    /// The words for a session whose own noted line gives nothing do not speak of the circuit's.
    @Test func aSessionWhoseOwnLineGivesNoLapsSaysSo() {
        let empty = TelemetrySession.empty
        #expect(LapsUnavailable(Self.entry([60]), readAs: empty) == .notTimed)
        #expect(LapsUnavailable(Self.entry([60], timing: .file()), readAs: empty) == .notTimed)
        let noted = LapsUnavailable(Self.entry([60], timing: .own(Self.circuits)), readAs: empty)
        #expect(noted == .notTimedByItsLine && noted?.words.contains("circuit") == false)
    }
}

extension LogbookEntry {
    fileprivate static func with(_ entry: LogbookEntry, timing: SessionTiming?, laps: [LapRecord]) -> LogbookEntry {
        var entry = entry
        (entry.lapTiming, entry.laps) = (timing, laps)
        return entry
    }
}

extension TelemetrySession {
    fileprivate static var empty: TelemetrySession {
        TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [])
    }
}
