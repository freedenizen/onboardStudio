import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// The sectors of a session read again as its circuit's are now (#934).
extension CircuitRetimerTests {
    func splitInTwo(_ entry: LogbookEntry) throws -> SectorSpec {
        let gates = SectorSpec(mode: .equalDistance, count: 2)
        try tracks.setTiming(sectors: gates, id: LogbookFilter.circuitKey(of: entry))
        return gates
    }

    @Test func sectorsAreReadAgainAndTheLapsStay() async throws {
        defer { files.forget() }
        let timed = try await sessions(1)[0]
        let own = try await counted(named: "file")
        let unnoted = try copy(of: own, named: "unnoted") { $0.lapTiming = nil }
        let unsaid = try copy(of: own, named: "unsaid") { $0.lapTiming?.sectors = nil }
        let gates = try splitInTwo(timed)
        let all = [timed, own, unnoted, unsaid]
        let behind = TimingsBehind(in: logbook.entries(), definitions: tracks.all())
        #expect(behind.line.isEmpty && Set(behind.sectors).isSuperset(of: all.map(\.id)))
        let retimer = retimer()
        undo.beginUndoGrouping()
        retimer.follow(.sectors, of: all.map(\.id), title: "", undo: undo)
        undo.endUndoGrouping()
        #expect(retimer.activity?.line == "Reading the sectors of 1 of 4 sessions again…")
        await retimer.finished()
        for entry in all {
            let after = try now(entry)
            #expect(after.laps.map(\.seconds) == entry.laps.map(\.seconds) && after.bestLap == entry.bestLap)
            #expect(after.sectorCount == 2 && after.lapTiming?.sectors == gates)
            #expect(after.optimalLap != nil && after.lapTiming?.source == (entry.lapTiming ?? own.lapTiming)?.source)
        }
        #expect(retimer.activity == nil, "nothing to say of it")
        #expect(undo.undoActionName == "Read Sectors Again")
        undo.undo()
        #expect(try all.map(now) == all)
    }

    /// Undo changes nothing the reading rests on here, so what lands after it has to be put back.
    @Test func sectorsReadAfterUndoArePutBack() async throws {
        defer { files.forget() }
        let timed = try await sessions(1)[0]
        _ = try splitInTwo(timed)
        let retimer = retimer()
        undo.beginUndoGrouping()
        retimer.follow(.sectors, of: [timed.id], title: "", undo: undo)
        undo.endUndoGrouping()
        while retimer.reading.isEmpty { await Task.yield() }
        undo.undo()
        await retimer.finished()
        #expect(try now(timed) == timed)
    }

    /// The file has other laps than are listed now: it is left, and said, and its sectors stay unread.
    @Test func sectorsAreNotReadIntoOtherLaps() async throws {
        defer { files.forget() }
        let timed = try await sessions(1)[0]
        let other = try copy(of: timed, named: "other") {
            $0.lapTiming = try .circuit(FileTimingTests.line(at: 60), sectors: SectorSpec())
        }
        _ = try splitInTwo(timed)
        let retimer = retimer()
        retimer.follow(.sectors, of: [other.id], title: "", undo: nil)
        await retimer.finished()
        #expect(try now(other) == other && retimer.left[other.id] == .unreadable)
        #expect(retimer.activity?.withoutLaps == 1)
    }
}

/// Two changes to a circuit while a session is read by the first (#934, trap 1).
extension CircuitRetimerTests {
    @Test func aReadingByTheLineBeforeDoesNotLandOverTheLineNow() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let (first, second) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 100))
        let (key, logbook, tracks) = (LogbookFilter.circuitKey(of: entry), logbook, tracks)
        try tracks.setTiming(line: first, id: key)
        let once = LogbookMappingReadingTests.Once()
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        let written = await writer.write(entry.id, keepingModified: true, withLaps: true) { entry, mappings, tracks in
            let outcome = LogbookReferences.followLine(of: &entry, through: mappings, tracks: tracks)
            once { try? tracks?.setTiming(line: second, id: key) }
            return outcome
        }
        #expect(written.outcome == .read && once.runs == 2 && written.entry?.lapTiming?.line == second)
    }

    /// Only what the circuit's line times follows it, whatever was asked for before the driver chose otherwise.
    @Test func whatTheDriverChoseIsNotFollowedAway() async throws {
        defer { files.forget() }
        let timed = try await sessions(1)[0]
        let line = try FileTimingTests.line(at: 60)
        try tracks.setTiming(line: line, id: LogbookFilter.circuitKey(of: timed))
        for timing in [SessionTiming.file(), .own(try FileTimingTests.line(at: 100)), .circuit(line)] {
            var entry = timed
            entry.lapTiming = timing
            let before = entry
            let outcome = LogbookReferences.followLine(of: &entry, through: LogbookMappings(), tracks: tracks)
            #expect(outcome == .nothingToDo && entry == before)
        }
    }

    @Test func anotherConfigurationsLineLeavesOutAsManyCrossings() async throws {
        defer { files.forget() }
        var entry = try await sessions(1)[0]
        entry.lapTiming = entry.lapTiming?.line.map { .circuit($0.leavingOut(1), sectors: SectorSpec()) }
        let club = try FileTimingTests.line(at: 60)
        try files.save("Club", line: club)
        let outcome = LogbookReferences.file(
            &entry, underConfiguration: "Club", through: LogbookMappings(), tracks: tracks)
        #expect(outcome == .read && entry.lapTiming?.line == club.leavingOut(1))
    }

    /// A configuration with no line of its own goes by the usual layout's, and is read with its own sectors.
    @Test func aConfigurationFollowsTheLineItGoesBy() async throws {
        defer { files.forget() }
        let usual = try await sessions(1)[0]
        let short = try copy(of: usual, named: "short") { $0.configuration = "Short" }
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(try await run(retimer, usual, to: line) == nil)
        await retimer.finished()
        #expect(try now(short).lapTiming == .circuit(line, sectors: SectorSpec()))
        // Given one of its own, the usual layout's sessions stay as they are.
        let own = try FileTimingTests.line(at: 100)
        let before = try now(usual)
        let move = CircuitLineMove(
            key: LogbookFilter.circuitKey(of: short), title: "Test", line: own,
            fresh: TrackDefinition(
                circuitID: short.circuitID ?? "", configuration: "Short", name: "Test", latitude: 0,
                longitude: 0))
        let problem = await retimer.move(
            move, timing: short.id, by: .circuit(own, configuration: "Short"), name: "Change Start/Finish", undo: nil)
        await retimer.finished()
        #expect(try problem == nil && now(usual) == before && kept(usual) == line && kept(short) == own)
        // It has a line and no turns, by which no file is told to be driven on it.
        #expect(try ConfigurationMatch.configuration(of: files.read(before), among: tracks.all()) == nil)
    }

    /// From the file itself: the line goes past some of its turns, and each keeps the number it had.
    @Test func theTurnsOfAFileKeepTheirNumbers() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let before = try files.read(entry)
        let line = try FileTimingTests.line(at: 100)
        let timing = SessionTiming.circuit(line, sectors: SectorSpec())
        let after = try #require(LogbookReferences.read(entry, by: timing, through: LogbookMappings(), tracks))
        let key = LogbookFilter.circuitKey(of: entry)
        let goals = entry.corners.map { Goal(circuitKey: key, target: .cornerTime(label: $0.label, seconds: 6)) }
        let kept = try #require(
            TurnPins.Kept(definition: tracks.definition(id: key), key: key, goals: goals, plan: nil))
        let pins = try #require(TurnPins(kept, before: before, after: after))
        #expect(pins.names.map(\.label) == entry.corners.map(\.label))
        #expect(TurnPins(kept, before: before, after: before) == nil)
        let retimer = retimer()
        #expect(try await run(retimer, entry, to: line, turns: pins.names) == nil)
        let labels = try now(entry).corners.map(\.label)
        #expect(labels != entry.corners.map(\.label) && Set(labels) == Set(entry.corners.map(\.label)))
    }
}
