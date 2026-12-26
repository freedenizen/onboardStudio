import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: what a session's kept laps were timed with, as a copy on its entry.
@Suite("What timed a session's laps (#934)", .serialized)
struct SessionTimingTests {
    static let line = LapLineSpec(latitude: 47, longitude: 11, headingDegrees: 90, ignoreFirstCrossings: 1)
    static let moved = LapLineSpec(latitude: 47.001, longitude: 11, headingDegrees: 92)
    static let gates = SectorSpec(mode: .manual, count: 2, lines: [LapLineSpec(latitude: 47.01, longitude: 11.01)])

    static var all: [SessionTiming] {
        [
            .file(), .file(sectors: gates), .circuit(line),
            .circuit(line, configuration: "Club Course", sectors: gates),
            .own(moved), .own(moved, sectors: SectorSpec()),
        ]
    }

    static func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "timing-\(UUID().uuidString)"))
    }

    static func entry(_ timing: SessionTiming? = nil) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/logs/a.csv", contentHash: "a", byteCount: 1, importerID: "racerender-csv"),
            circuitID: "Q1", laps: [.init(number: 1, seconds: 60, isComplete: true)])
        entry.lapTiming = timing
        return entry
    }

    static func decoded(_ json: String) throws -> LogbookEntry {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LogbookEntry.self, from: Data(json.utf8))
    }

    /// An entry of the build before, with `timing` as a key it did not have.
    static func json(timing: String? = nil) -> String {
        """
        {
          "id" : "6F9619FF-8B86-D011-B42D-00C04FC964FF",
          "file" : { "path" : "/logs/a.csv", "contentHash" : "a", "byteCount" : 1, "importerID" : "racerender-csv" },
          "circuitID" : "Q1", "laps" : [ { "number" : 1, "seconds" : 60, "isComplete" : true } ],
          \(timing.map { "\"lapTiming\" : \($0)," } ?? "")
          "added" : "2026-12-24T10:00:00Z", "modified" : "2026-12-24T10:00:00Z"
        }
        """
    }

    @Test func anEntrySavedBeforeSaysNothingOfWhatTimedIt() throws {
        let entry = try Self.decoded(Self.json())
        #expect(entry.lapTiming == nil && entry.laps.count == 1)
        // Saved again it still says nothing: opening the Logbook notes nothing by itself.
        let logbook = Self.temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try logbook.save(entry)
        #expect(try !String(contentsOf: logbook.url(for: entry.id), encoding: .utf8).contains("lapTiming"))
    }

    @Test(arguments: all) func everyKindIsKeptWithTheEntry(_ timing: SessionTiming) throws {
        let logbook = Self.temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = Self.entry(timing)
        try logbook.save(entry)
        #expect(logbook.entry(id: entry.id)?.lapTiming == timing)
    }

    /// Damaged, or from a later build that knows another kind: the entry is still read, laps and all.
    @Test(arguments: [
        #"{ "source" : "transponder" }"#, #"{ "source" : "circuit" }"#, #"{ "source" : "own", "sectors" : {} }"#,
        #"{}"#, #""file""#, "null",
    ])
    func oneThatCannotBeReadIsAsIfItWereAbsent(_ timing: String) throws {
        let entry = try Self.decoded(Self.json(timing: timing))
        #expect(entry.lapTiming == nil && entry.laps.count == 1 && entry.circuitID == "Q1")
    }

    @Test func theFilesOwnLapsHaveNoLineAndOnlyTheCircuitsAConfiguration() throws {
        #expect(SessionTiming.file().line == nil)
        #expect(SessionTiming.circuit(Self.line, configuration: "  ").configuration == nil, "the usual layout")
        #expect(SessionTiming.circuit(Self.line, configuration: " Club Course ").configuration == "Club Course")
        let entry = try Self.decoded(
            Self.json(
                timing: #"{ "source" : "file", "line" : { "latitude" : 1, "longitude" : 2 }, "configuration" : "X" }"#))
        #expect(entry.lapTiming == .file())
    }

    @Test func itGoesWithTheSessionToAnotherLogbook() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "t-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let there = Logbook(directory: root.appending(path: "there"))
        let entry = Self.entry(.own(Self.moved, sectors: Self.gates))
        try LogbookTransfer.export([entry], to: root.appending(path: "folder"))
        try LogbookTransfer.import(from: root.appending(path: "folder"), into: there)
        #expect(there.entries().first?.lapTiming == entry.lapTiming)
    }

    @Test func undoPutsTheTimingBackWithTheLaps() throws {
        let logbook = Self.temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = Self.entry(.file())
        try logbook.save(entry)
        let before = logbook.snapshot()
        var timed = try #require(logbook.entry(id: entry.id))
        timed.lapTiming = .own(Self.moved)
        timed.laps[0].seconds = 61
        try logbook.save(timed)
        try logbook.apply(LogbookChange(from: before, to: logbook.snapshot()).reversed)
        let back = try #require(logbook.entry(id: entry.id))
        #expect(back.lapTiming == .file() && back.laps[0].seconds == 60)
    }

    // MARK: - What the edit is called

    @Test func anEditOfTheTimingIsNamedForWhatWasPlaced() {
        func name(_ old: SessionTiming?, _ new: SessionTiming?) -> String {
            LogbookEditName.of(Self.entry(old), Self.entry(new))
        }
        #expect(name(.own(Self.line), .own(Self.moved)) == "Change Start/Finish")
        #expect(name(.file(), .own(Self.moved)) == "Change Start/Finish")
        #expect(name(nil, .own(Self.moved, sectors: SectorSpec())) == "Change Start/Finish")
        #expect(name(.file(sectors: SectorSpec()), .file(sectors: Self.gates)) == "Change Sectors")
        #expect(
            name(.circuit(Self.line, sectors: SectorSpec()), .circuit(Self.moved, sectors: Self.gates))
                == "Change Start/Finish and Sectors")
        // Chosen, not placed.
        #expect(name(.file(), .circuit(Self.line)) == "Change Lap Timing")
        #expect(name(.own(Self.line), .file()) == "Change Lap Timing")
        #expect(name(.own(Self.line), nil) == "Change Lap Timing")
        #expect(name(.circuit(Self.line), .circuit(Self.line, configuration: "Club")) == "Change Lap Timing")
    }

    /// Timed by another line there are other laps, and other marks on them: still named for the timing.
    @Test func moreLapsOrFewerDoNotNameIt() {
        let old = Self.entry(.own(Self.line))
        func retimed(_ laps: [LogbookEntry.LapRecord], _ timing: SessionTiming? = .own(Self.moved)) -> LogbookEntry {
            var new = old
            new.lapTiming = timing
            new.laps = laps
            return new
        }
        let two: [LogbookEntry.LapRecord] = [
            .init(number: 1, seconds: 61, isComplete: true), .init(number: 2, seconds: 62, isComplete: true),
        ]
        #expect(LogbookEditName.of(old, retimed(two)) == "Change Start/Finish")
        #expect(LogbookEditName.of(old, retimed([])) == "Change Start/Finish")
        #expect(LogbookEditName.of(old, retimed(two, .file())) == "Change Lap Timing")
        var marked = retimed(two)
        marked.lapMarks = [LapMark(time: 30, reason: .traffic)]
        #expect(LogbookEditName.of(old, marked) == "Change Start/Finish")
        var elsewhere = retimed(two, .circuit(Self.moved, configuration: "Club Course"))
        elsewhere.configuration = "Club Course"
        #expect(LogbookEditName.of(old, elsewhere) == "Change Configuration")
        elsewhere.notes = "Wet"
        #expect(LogbookEditName.of(old, elsewhere) == "Change Session")
    }

    /// Another configuration brings another line with it, and is what the driver changed.
    @Test func anotherConfigurationIsNamedForItself() {
        let old = Self.entry(.circuit(Self.line))
        var new = Self.entry(.circuit(Self.moved, configuration: "Club Course"))
        new.id = old.id
        new.configuration = "Club Course"
        #expect(LogbookEditName.of(old, new) == "Change Configuration")
    }

    // MARK: - Reading by it

    /// A session of one lap of `seconds`, as its file is read.
    static func session(_ seconds: Double) -> TelemetrySession {
        var session = TelemetrySession(info: SessionInfo(sourceFormat: "x"), channels: [])
        session.laps = [Lap(number: 1, start: 0, end: seconds, isComplete: true)]
        return session
    }

    @Test func aFileIsReadByWhatIsNoted() {
        var entry = LogbookMappingsTests.entry("a")
        func settings() -> DataInputSettings { entry.readingSettings(mapping: AttributeMappingTable()) }
        #expect(settings().lapLine == nil && settings().sectors == SectorSpec())
        let (line, sectors) = (LapLineSpec(latitude: 1, longitude: 2), SectorSpec(count: 4))
        entry.lapTiming = .file(sectors: sectors)
        #expect(settings().lapLine == nil && settings().sectors == sectors)
        entry.lapTiming = .circuit(line)
        #expect(settings().lapLine == line && settings().sectors == SectorSpec())
        // Runs have their own two lines.
        let (start, finish) = (LapLineSpec(latitude: 3, longitude: 4), LapLineSpec(latitude: 5, longitude: 6))
        entry.runLines = RunLines(start: start, finish: finish)
        entry.lapTiming = .own(line, sectors: sectors)
        #expect(settings().lapLine == start && settings().runFinishLine == finish)
        #expect(settings().sectors == SectorSpec())
    }

    @Test func onlyWhatGivesItsLapsIsNoted() {
        let line = SessionTiming.circuit(LapLineSpec(latitude: 1, longitude: 2))
        var entry = LogbookMappingsTests.entry("a")
        entry.note(line, of: Self.session(60))
        #expect(entry.lapTiming == nil, "it lists no laps")
        entry.laps = [.init(number: 1, seconds: 60, isComplete: true)]
        entry.note(line, of: Self.session(61))
        #expect(entry.lapTiming == nil, "other laps")
        entry.note(line, of: Self.session(60))
        #expect(entry.lapTiming == line)
        entry.note(.file(), of: Self.session(60))
        #expect(entry.lapTiming == line, "noted already")
    }

    @Test func aReadingCarriesWhatItNotedAndIsNotPutOverAnother() {
        let base = LogbookMappingsTests.entry("a")
        var read = base
        read.lapTiming = .file()
        #expect(base.takingFigures(from: read).lapTiming == .file())
        #expect(base.takingLaps(from: read).lapTiming == .file())
        #expect(base.isRead(as: base) && !read.isRead(as: base))
    }

    @Test func aSessionTimedInRunsOrPutBackToLapsHasNothingNoted() {
        var entry = LogbookMappingsTests.entry("a")
        let line = LapLineSpec(latitude: 1, longitude: 2)
        for lines in [RunLines(start: line, finish: line), nil] {
            entry.lapTiming = .own(line)
            entry.readRuns(lines, of: Self.session(60), among: [])
            #expect(entry.lapTiming == nil && entry.runLines == lines)
        }
    }

    /// Two that cut a lap alike are noted alike, however they came to be noted.
    @Test func sectorsAreNotedByWhatTheyGoBy() throws {
        var skipping = Self.gates.lines
        skipping[0].ignoreFirstCrossings = 1
        let shapes = [
            (SectorSpec(count: 4, lines: Self.gates.lines), SectorSpec(count: 4)),
            (SectorSpec(mode: .cornerAware, lines: Self.gates.lines), SectorSpec(mode: .cornerAware)),
            (SectorSpec(mode: .manual, count: 9, lines: skipping), Self.gates),
        ]
        for (spec, plain) in shapes {
            #expect(spec != plain && spec.cut == plain.cut)
            #expect(SessionTiming.file(sectors: spec) == .file(sectors: plain))
            var timing = SessionTiming.own(Self.line)
            timing.sectors = spec
            #expect(timing == .own(Self.line, sectors: plain))
            let json = try #require(String(data: JSONEncoder().encode(spec), encoding: .utf8))
            let decoded = try Self.decoded(Self.json(timing: "{ \"source\" : \"file\", \"sectors\" : \(json) }"))
            #expect(decoded.lapTiming == .file(sectors: plain))
        }
        #expect(SectorSpec(count: 4).cut != SectorSpec(count: 3).cut)
        #expect(Self.gates.cut != SectorSpec(mode: .manual).cut)
    }
}
