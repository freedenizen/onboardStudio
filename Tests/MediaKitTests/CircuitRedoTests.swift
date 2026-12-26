import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Redo of a step whose line and sectors could not be saved after the sheet's session was timed, and whose laps could
/// not be put back either (#934): what it does then is the whole of what was asked for, or as much as still can be.
extension CircuitRetimerTests {
    /// Asks for `line` and quarters from `entry` with neither the circuit nor, a moment later, the Logbook to be written,
    /// and takes that back.
    private func failAndUndo(_ entry: LogbookEntry, line: LapLineSpec) async -> CircuitRetimer {
        let folders = [logbookFolder, files.directory.appending(path: "Tracks")]
        func allow(_ mode: Int) {
            for folder in folders {
                try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: folder.path)
            }
        }
        let heard = Heard()
        heard.onWrite = { allow(0o555) }
        let retimer = retimer(heard)
        undo.beginUndoGrouping()
        let problem = await retimer.make(
            CircuitChange(
                key: LogbookFilter.circuitKey(of: entry), title: "Test", line: line, sectors: Self.quarters),
            timing: entry.id, by: .circuit(line, sectors: Self.quarters), name: "Change", undo: undo)
        undo.endUndoGrouping()
        allow(0o755)
        heard.onWrite = {}
        #expect(problem == .lapsNotPutBack && logbook.entry(id: entry.id)?.lapTiming?.line == line)
        undo.undo()
        return retimer
    }

    /// The sheet's session keeps the laps it has: those by a line that the circuit never had are not put forward.
    @Test func aLineThatWasNeverSavedGivesNoLapsUnderAnotherPlacedSince() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let retimer = try await failAndUndo(all[0], line: FileTimingTests.line(at: 60))
        #expect(try all.map(now) == all)
        let since = try FileTimingTests.line(at: 100)
        try tracks.setTiming(line: since, id: LogbookFilter.circuitKey(of: all[0]))
        undo.redo()
        await retimer.finished()
        #expect(kept(all[0]) == since && keptSectors(all[0]) == Self.quarters)
        for entry in all {
            #expect(try now(entry).lapTiming?.line == entry.lapTiming?.line && isSplit(entry, into: Self.quarters))
            #expect(try laps(entry) == entry.laps.map(\.seconds))
        }
        #expect(
            retimer.activity?.trouble
                == "The circuit's line has been placed elsewhere since, so only the sectors were redone.")
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && kept(all[0]) == since)
    }

    /// The circuit's line was chosen in the sheet for a session that its file, or a line of its own, had timed. Those are
    /// not read for the circuit's line, so the choice comes again with it.
    @Test(arguments: [SessionTiming.Source.own, .file]) func theChoiceMadeInTheSheetComesAgain(
        from source: SessionTiming.Source
    ) async throws {
        defer { files.forget() }
        let others = try await sessions(2)
        let chosen = try copy(of: others[0], named: "chosen") {
            $0.lapTiming =
                source == .file ? .file() : try .own(#require($0.lapTiming?.line), sectors: SectorSpec())
        }
        let all = others + [chosen]
        let line = try FileTimingTests.line(at: 60)
        let retimer = await failAndUndo(chosen, line: line)
        #expect(try all.map(now) == all && kept(chosen) == others[0].lapTiming?.line)
        undo.redo()
        await retimer.finished()
        #expect(kept(chosen) == line && keptSectors(chosen) == Self.quarters)
        for entry in all {
            #expect(try now(entry).lapTiming == .circuit(line, sectors: Self.quarters))
            #expect(try isSplit(entry, into: Self.quarters))
        }
        #expect(retimer.activity?.trouble == nil)
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && kept(chosen) == others[0].lapTiming?.line)
        #expect(keptSectors(chosen) == SectorSpec())
    }

    /// The sectors were changed since: the choice comes with the line, and the session is split as the circuit is now.
    @Test func theChoiceComesAgainUnderSectorsChangedSince() async throws {
        defer { files.forget() }
        let others = try await sessions(2)
        let chosen = try copy(of: others[0], named: "chosen") {
            $0.lapTiming = try .own(#require($0.lapTiming?.line), sectors: SectorSpec())
        }
        let line = try FileTimingTests.line(at: 60)
        let retimer = await failAndUndo(chosen, line: line)
        try tracks.setTiming(sectors: Self.halves, id: LogbookFilter.circuitKey(of: chosen))
        undo.redo()
        await retimer.finished()
        #expect(kept(chosen) == line && keptSectors(chosen) == Self.halves)
        for entry in others + [chosen] {
            #expect(try now(entry).lapTiming == .circuit(line, sectors: Self.halves))
        }
    }
}
