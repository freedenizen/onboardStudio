import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A circuit's sectors changed, alone or with its line (#934): every session there is split again, whatever times its
/// laps, and Undo takes back what is still as the step left it.
extension CircuitRetimerTests {
    static let quarters = SectorSpec(mode: .equalDistance, count: 4)
    static let halves = SectorSpec(mode: .equalDistance, count: 2)

    /// Splits the circuit into `sectors`, from the sheet on `entry`.
    func split(
        _ retimer: CircuitRetimer, _ entry: LogbookEntry, into sectors: SectorSpec, line: LapLineSpec? = nil
    ) async -> CircuitRetimer.Problem? {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        return await retimer.make(
            CircuitChange(key: LogbookFilter.circuitKey(of: entry), title: "Test", line: line, sectors: sectors),
            timing: entry.id, by: line.map { .circuit($0, sectors: sectors) },
            name: LogbookEditName.changingTiming(line: line != nil, sectors: true), undo: undo)
    }

    func keptSectors(_ entry: LogbookEntry) -> SectorSpec? {
        tracks.definition(id: LogbookFilter.circuitKey(of: entry))?.sectors.cut
    }

    /// Whether its whole laps have a time for each of `count` sectors, and it says so.
    func isSplit(_ entry: LogbookEntry, into sectors: SectorSpec) throws -> Bool {
        let now = try now(entry)
        return now.lapTiming?.sectors == sectors.cut
            && now.laps.filter(\.isComplete).allSatisfy { $0.sectors.count == sectors.count }
    }

    func laps(_ entry: LogbookEntry) throws -> [Double?] { try now(entry).laps.map(\.seconds) }

    // MARK: - Changing them

    @Test func sectorsReachEverySessionWhateverTimesIt() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let own = try copy(of: all[0], named: "own") {
            $0.lapTiming = $0.lapTiming?.line.map { .own($0, sectors: SectorSpec()) }
            $0.coaching = CoachingSettings(dataInputID: InputID($0.id))
            $0.coaching?.lap = 1
            $0.coaching?.reference = .logbook(entryID: all[1].id, lap: 2)
        }
        let counted = try await counted(named: "counted")
        let short = try copy(of: all[0], named: "short") { $0.configuration = "Short" }
        let untimed = try untimed(all[0], named: "untimed")
        let everyone = all + [own, counted]
        let retimer = retimer()
        #expect(await split(retimer, all[1], into: Self.quarters) == nil)
        #expect(keptSectors(all[0]) == Self.quarters && undo.undoActionName == "Change Sectors")
        #expect(retimer.activity?.line == "Reading the sectors of 1 of 5 sessions at Test again…")
        await retimer.finished()
        for entry in everyone {
            #expect(try isSplit(entry, into: Self.quarters) && laps(entry) == entry.laps.map(\.seconds))
            #expect(try now(entry).lapTiming?.line == entry.lapTiming?.line)
        }
        #expect(
            try now(own).coaching == own.coaching, "the laps are the same ones, of the session it is read against too")
        #expect(try now(short) == short && now(untimed) == untimed && kept(all[0]) == all[0].lapTiming?.line)
        #expect(retimer.activity == nil, "nothing to say of it")
        undo.undo()
        await retimer.finished()
        #expect(try everyone.map(now) == everyone && keptSectors(all[0]) == SectorSpec())
        undo.redo()
        await retimer.finished()
        #expect(try everyone.allSatisfy { try isSplit($0, into: Self.quarters) })
    }

    @Test func aLineAndSectorsAreOneStep() async throws {
        defer { files.forget() }
        let all = try await sessions(3)
        let own = try copy(of: all[0], named: "own") {
            $0.lapTiming = $0.lapTiming?.line.map { .own($0, sectors: SectorSpec()) }
        }
        let gone = try copy(of: own, named: "gone")
        try FileManager.default.removeItem(atPath: gone.file.path)
        let everyone = all + [own, gone]
        let line = try FileTimingTests.line(at: 60)
        let expected = try FileTimingTests.seconds(of: #require(all[0].resolveFile()), by: line)
        let retimer = retimer()
        let reach = await retimer.reach(
            of: CircuitChange(
                key: LogbookFilter.circuitKey(of: own), title: "", line: line, sectors: Self.quarters),
            besides: all[0].id)
        #expect(
            reach.retiming.words(missing: reach.missing)
                == "Also times 2 other sessions here again and splits 1 more into these sectors; 2 keep lines of their "
                + "own; 1 keeps its sectors, as its file is not there.")
        #expect(await split(retimer, all[0], into: Self.quarters, line: line) == nil)
        #expect(undo.undoActionName == "Change Start/Finish and Sectors")
        #expect(retimer.activity?.line == "Reading 2 of 5 sessions at Test again…")
        await retimer.finished()
        for entry in all { #expect(try laps(entry) == expected && isSplit(entry, into: Self.quarters)) }
        #expect(try laps(own) == own.laps.map(\.seconds) && isSplit(own, into: Self.quarters))
        let summary = try #require(retimer.activity?.summary)
        #expect(summary.hasPrefix("4 sessions timed or split again."))
        #expect(summary.hasSuffix("1 session kept what it had: its file is not there."))
        #expect(kept(all[0]) == line && keptSectors(all[0]) == Self.quarters)
        undo.undo()
        await retimer.finished()
        #expect(try everyone.map(now) == everyone && !undo.canUndo)
        #expect(kept(all[0]) == all[0].lapTiming?.line && keptSectors(all[0]) == SectorSpec())
    }

    /// The session gets a line of its own and the circuit other sectors, which it is split into with the others.
    @Test func aLineOfItsOwnAndTheCircuitsSectorsAreOneStep() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        undo.beginUndoGrouping()
        let problem = await retimer.make(
            CircuitChange(key: LogbookFilter.circuitKey(of: all[0]), title: "Test", sectors: Self.quarters),
            timing: all[0].id, by: .own(line, sectors: Self.quarters), name: "Change", undo: undo)
        undo.endUndoGrouping()
        await retimer.finished()
        #expect(try problem == nil && now(all[0]).lapTiming == .own(line, sectors: Self.quarters))
        #expect(
            try all.allSatisfy { try isSplit($0, into: Self.quarters) } && laps(all[1]) == all[1].laps.map(\.seconds))
        #expect(kept(all[0]) == all[0].lapTiming?.line && retimer.activity == nil)
        undo.undo()
        await retimer.finished()
        #expect(try all.map(now) == all && keptSectors(all[0]) == SectorSpec())
    }

    /// The line passes it by, so it keeps its laps; its sectors are the circuit's all the same.
    @Test func oneTheLineGivesNoLapsIsSplitAllTheSame() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        try tracks.setTiming(
            line: FileTimingTests.uncrossed(), sectors: Self.quarters, id: LogbookFilter.circuitKey(of: entry))
        var read = entry
        #expect(LogbookReferences.followBoth(of: &read, through: LogbookMappings(), tracks: tracks) == .unreadable)
        #expect(read.lapTiming == .circuit(try #require(entry.lapTiming?.line), sectors: Self.quarters))
        #expect(read.laps.map(\.seconds) == entry.laps.map(\.seconds) && read.laps[1].sectors.count == 4)
    }

    /// Each gate has its time on the best lap, in the order the driver placed them; one the lap does not cross divides
    /// nothing, and is said to.
    @Test func theSheetKnowsWhereEachGateIsCrossed() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        let file = try files.read(entry)
        let (late, early) = try (FileTimingTests.line(at: 60), FileTimingTests.line(at: 30))
        let gates = try SectorSpec(mode: .manual, lines: [late, FileTimingTests.uncrossed(), early])
        let line = try #require(entry.lapTiming?.line)
        let preview = TimingPreview(of: file, line: line, sectors: gates, marks: [])
        let (first, last) = try (#require(preview.gateTimes[2]), #require(preview.gateTimes[0]))
        #expect(preview.gateTimes.count == 3 && preview.gateTimes[1] == nil && first < last)
        #expect(preview.sectorTimes == [first, last] && preview.bestLap?.contains(first) == true)
        #expect(TimingPreview(of: file, line: line, sectors: Self.quarters, marks: []).gateTimes.isEmpty)
        // One the car went through on its way to the line has the time of the lap, not of that.
        let before = try SectorSpec(mode: .manual, lines: [FileTimingTests.line(at: 10)])
        let passed = TimingPreview(of: file, line: line, sectors: before, marks: [])
        #expect(try passed.bestLap?.contains(#require(passed.gateTimes[0])) == true && passed.sectorTimes.count == 1)
    }

    @Test func nothingIsReadForSectorsThatCouldNotBeKept() async throws {
        defer { files.forget() }
        let all = try await sessions(2)
        let retimer = retimer()
        let folder = files.directory.appending(path: "Tracks")
        try await locked(folder) {
            #expect(await split(retimer, all[0], into: Self.quarters) == .notKept("sectors"))
        }
        await retimer.finished()
        #expect(try all.map(now) == all && retimer.activity == nil && undo.undoActionName.isEmpty)
    }

    /// The drive ended just after its first whole lap by the circuit's line, before another further on is crossed twice.
    private func stoppedShort() async throws -> LogbookEntry {
        let other = FileTimingTests()
        defer { other.forget() }
        let line = try FileTimingTests.line(at: 20)
        try other.save(line: line)
        let file = try other.lapless()
        let whole = try FormatDetector.importSession(at: file)
        let end = try #require(whole.timed(by: line).laps.first { $0.isComplete }?.end)
        let count = try #require(whole[.latitude]).times.count { $0 <= end + 1 }
        var rows = 0
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        let short = lines.filter { line in
            rows += line.first?.isNumber == true ? 1 : 0
            return rows <= count
        }
        let url = other.directory.appending(path: "short.csv")
        try short.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return try await copy(of: other.add(url), named: "short")
    }

    /// Line and sectors together, and a session the line gives no laps: it is split all the same, with none beside it
    /// that is only split.
    @Test func oneTheMovedLineGivesNoLapsIsSplitWithTheOthers() async throws {
        defer { files.forget() }
        let first = try await sessions(1)[0]
        let short = try await stoppedShort()
        try #require(short.completeLapCount == 1 && short.lapTiming?.source == .circuit)
        let line = try FileTimingTests.line(at: 60)
        let retimer = retimer()
        #expect(await split(retimer, first, into: Self.quarters, line: line) == nil)
        await retimer.finished()
        #expect(try isSplit(short, into: Self.quarters) && laps(short) == short.laps.map(\.seconds))
        #expect(try now(short).lapTiming?.line == short.lapTiming?.line)
        #expect(offered(by: retimer).sectors.isEmpty)
    }
}
