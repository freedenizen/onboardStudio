import Foundation
import Importers
import Testing

@testable import ProjectModel
@testable import TelemetryKit

/// #936: how a session's other logger lies against its own file is kept on the session, and nothing but the driver,
/// or Undo of what set it, takes it away.
@Suite("How a session's other logger is lined up (#936)")
struct LoggerLineUpTests {
    static let byRPM = LoggerLineUp(offset: 17.5, origin: .match(role: "rpm", score: 0.98))
    static let byHand = LoggerLineUp(offset: -3.25, origin: .byHand)

    static func source(_ name: String, _ lineUp: LoggerLineUp? = nil) -> LogbookEntry.SourceFile {
        .init(path: "/logs/\(name)", contentHash: name, byteCount: 10, importerID: "racechrono-csv", lineUp: lineUp)
    }

    static func session(_ further: [LogbookEntry.SourceFile] = [source("ecu.csv")]) -> LogbookEntry {
        var entry = LogbookEntry(file: source("gps.csv"), car: "GR86")
        entry.furtherFiles = further
        return entry
    }

    /// A Logbook of its own with `entry` in it, and how its first other logger is lined up there now.
    struct Kept {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "line-up-\(UUID().uuidString)"))
        let id: UUID

        init(_ entry: LogbookEntry = LoggerLineUpTests.session()) throws {
            id = entry.id
            try logbook.save(entry)
        }

        var entry: LogbookEntry? { logbook.entry(id: id) }
        var lineUp: LoggerLineUp? { entry?.furtherFiles.first?.lineUp }

        @discardableResult
        func lineUp(as lineUp: LoggerLineUp?) throws -> Bool {
            try logbook.lineUpFurtherFile(contentHash: "ecu.csv", of: id, as: lineUp)
        }

        /// One step of the Logbook's Undo.
        func step(_ body: () throws -> Void) throws -> LogbookChange {
            let before = logbook.snapshot()
            try body()
            return LogbookChange(from: before, to: logbook.snapshot())
        }

        func write(_ change: (inout LogbookEntry) -> Void) throws {
            var entry = try #require(entry)
            change(&entry)
            try logbook.save(entry)
        }

        func forget() { try? FileManager.default.removeItem(at: logbook.directory) }
    }

    // MARK: - In the session's file

    @Test func aLoggerKeptBeforeIsNotLinedUp() throws {
        let json = #"{ "path": "/logs/ecu.csv", "contentHash": "a", "byteCount": 12, "importerID": "x" }"#
        let file = try JSONDecoder().decode(LogbookEntry.SourceFile.self, from: Data(json.utf8))
        #expect(file.lineUp == nil && file.path == "/logs/ecu.csv" && file.bookmark == nil)
        // And is written as it was.
        #expect(try String(bytes: JSONEncoder().encode(file), encoding: .utf8)?.contains("lineUp") == false)
    }

    @Test(arguments: [
        (byRPM, #"{ "offset": 17.5, "origin": "match", "role": "rpm", "score": 0.98 }"#),
        (byHand, #"{ "offset": -3.25, "origin": "byHand" }"#),
    ])
    func itIsKeptInTheSessionsFile(_ lineUp: LoggerLineUp, _ json: String) throws {
        #expect(try JSONDecoder().decode(LoggerLineUp.self, from: Data(json.utf8)) == lineUp)
        let kept = try Kept()
        defer { kept.forget() }
        #expect(try kept.lineUp(as: lineUp))
        #expect(kept.lineUp == lineUp)
    }

    /// The session is read all the same, and the logger is still on it.
    @Test(arguments: [
        #"{ "offset": 1, "origin": "aWayOfALaterBuild" }"#, #"{ "offset": 1, "origin": "match" }"#, #""nonsense""#,
        #"{ "origin": "byHand" }"#,
    ])
    func oneThatCannotBeReadIsNone(_ lineUp: String) throws {
        let json = """
            { "path": "/logs/ecu.csv", "contentHash": "a", "byteCount": 12, "importerID": "x", "lineUp": \(lineUp) }
            """
        let file = try JSONDecoder().decode(LogbookEntry.SourceFile.self, from: Data(json.utf8))
        #expect(file.contentHash == "a" && file.lineUp == nil)
    }

    @Test func itGoesWithTheSessionToAnotherLogbook() throws {
        let kept = try Kept(Self.session([Self.source("ecu.csv", Self.byHand)]))
        let folder = kept.logbook.directory.appending(path: "export")
        let other = Logbook(directory: kept.logbook.directory.appending(path: "other"))
        defer { kept.forget() }
        try LogbookTransfer.export([try #require(kept.entry)], to: folder)
        try LogbookTransfer.import(from: folder, into: other)
        #expect(other.entry(id: kept.id)?.furtherFiles.first?.lineUp == Self.byHand)
    }

    // MARK: - Lining one up

    @Test func onlyALoggerThatIsOnTheSessionIsLinedUp() throws {
        let kept = try Kept()
        defer { kept.forget() }
        #expect(try !kept.logbook.lineUpFurtherFile(contentHash: "can.csv", of: kept.id, as: Self.byRPM))
        #expect(try !kept.logbook.lineUpFurtherFile(contentHash: "gps.csv", of: kept.id, as: Self.byRPM), "its own")
        #expect(try !kept.logbook.lineUpFurtherFile(contentHash: "ecu.csv", of: UUID(), as: Self.byRPM))
        #expect(try !kept.lineUp(as: LoggerLineUp(offset: .nan, origin: .byHand)), "it could not be written")
        #expect(try !kept.lineUp(as: nil), "it is not lined up already")
        #expect(kept.entry?.furtherFiles == Self.session().furtherFiles && kept.entry?.file.lineUp == nil)
        #expect(try kept.lineUp(as: Self.byRPM))
        #expect(try !kept.lineUp(as: Self.byRPM), "nothing changed")
        #expect(try kept.lineUp(as: nil))
        #expect(kept.lineUp == nil)
    }

    /// The same logger added once more, by another video, stays as it is lined up.
    @Test func addingItAgainLeavesItLinedUp() throws {
        let kept = try Kept()
        defer { kept.forget() }
        try kept.lineUp(as: Self.byHand)
        try kept.logbook.addFurtherFile(Self.source("ecu.csv"), to: kept.id)
        #expect(kept.lineUp == Self.byHand)
    }

    /// Only a match good enough to trust is one to keep (#842).
    @Test func onlyAConvincingMatchIsKept() throws {
        func read(_ name: String) throws -> TelemetrySession {
            let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Fixtures")
            return try FormatDetector.importSession(at: fixtures.appending(path: name))
        }
        let match = try #require(
            DataAlignment.align(read(".line-up/line-up-ecu.csv"), to: read(".line-up/line-up-logger.csv")))
        let lineUp = try #require(LoggerLineUp(match))
        #expect(lineUp.offset == match.offset && lineUp.origin == .match(role: "rpm", score: match.score))

        // As alike, over too little to say so; and long enough, and not alike.
        func result(score: Double, overlap: Double) -> DataAlignment.Result {
            .init(
                offset: 1, role: .rpm, score: score, prominence: 0, hasRival: true, overlap: overlap,
                minimumOverlap: DataAlignment.defaultMinimumOverlap, begins: 1)
        }
        #expect(LoggerLineUp(result(score: 0.99, overlap: 2)) == nil)
        #expect(LoggerLineUp(result(score: 0.6, overlap: 200)) == nil)
        #expect(LoggerLineUp(result(score: 0.99, overlap: 200)) != nil)
    }

    // MARK: - Undo

    @Test func liningUpIsTakenBackAndMadeAgain() throws {
        let kept = try Kept()
        defer { kept.forget() }
        try kept.lineUp(as: Self.byRPM)
        let step = try kept.step { try kept.lineUp(as: Self.byHand) }
        let undone = try kept.logbook.apply(step.reversed)
        #expect(kept.lineUp == Self.byRPM)
        try kept.logbook.apply(undone.reversed)
        #expect(kept.lineUp == Self.byHand)
        #expect(LogbookEditName.liningUpFurtherFile(named: "ecu.csv") == "Line Up ecu.csv")
    }

    /// Lined up in the background, which is no step of Undo, after a note was written.
    @Test func undoingAnotherEditLeavesItLinedUp() throws {
        let kept = try Kept()
        defer { kept.forget() }
        let note = try kept.step { try kept.write { $0.notes = "Windy" } }
        try kept.lineUp(as: Self.byRPM)
        let undone = try kept.logbook.apply(note.reversed)
        #expect(kept.entry?.notes.isEmpty == true && kept.lineUp == Self.byRPM)
        try kept.logbook.apply(undone.reversed)
        #expect(kept.entry?.notes == "Windy" && kept.lineUp == Self.byRPM)
    }

    /// A line-up set since the one being taken back is not that one's to change.
    @Test func undoingALineUpLeavesOneMadeSince() throws {
        let kept = try Kept()
        defer { kept.forget() }
        let step = try kept.step { try kept.lineUp(as: Self.byRPM) }
        try kept.lineUp(as: Self.byHand)
        try kept.logbook.apply(step.reversed)
        #expect(kept.lineUp == Self.byHand)
    }

    /// Added in one step and lined up after it: Redo of the step has it lined up too.
    @Test func aLoggerAddedAgainByRedoIsStillLinedUp() throws {
        let kept = try Kept(Self.session([]))
        defer { kept.forget() }
        let added = try kept.step { try kept.logbook.addFurtherFile(Self.source("ecu.csv"), to: kept.id) }
        try kept.lineUp(as: Self.byRPM)
        let undone = try kept.logbook.apply(added.reversed)
        #expect(kept.entry?.furtherFiles.isEmpty == true)
        let redone = try kept.logbook.apply(undone.reversed)
        #expect(kept.lineUp == Self.byRPM)
        try kept.logbook.apply(redone.reversed)
        #expect(kept.entry?.furtherFiles.isEmpty == true)
    }

    @Test func aLoggerPutBackOnItsSessionIsStillLinedUp() throws {
        let kept = try Kept()
        defer { kept.forget() }
        try kept.lineUp(as: Self.byHand)
        let removed = try kept.step { try kept.logbook.removeFurtherFile(contentHash: "ecu.csv", from: kept.id) }
        #expect(kept.entry?.furtherFiles.isEmpty == true)
        try kept.logbook.apply(removed.reversed)
        #expect(kept.lineUp == Self.byHand)
    }

    /// What is said of the line-ups in the step that takes one back says nothing of the rest: a mapping written
    /// since, which has an Undo of its own, is there after Undo and after Redo (#932).
    @Test func aMappingWrittenSinceStaysThroughUndoAndRedo() throws {
        let kept = try Kept()
        defer { kept.forget() }
        let note = try kept.step { try kept.write { $0.notes = "Windy" } }
        let mapping = AttributeMappingTable(["rpm": AttributeMapping(source: "Engine")])
        try kept.write { $0.ownMapping = mapping }
        try kept.lineUp(as: Self.byRPM)
        let undone = try kept.logbook.apply(note.reversed)
        #expect(kept.entry?.ownMapping == mapping && kept.lineUp == Self.byRPM)
        try kept.logbook.apply(undone.reversed)
        #expect(kept.entry?.ownMapping == mapping && kept.lineUp == Self.byRPM)
    }

    // MARK: - Beside other writes

    /// A window's copy of the session, from before it was lined up, is saved with a note; and the file of the session
    /// was being read again meanwhile.
    @Test func anOlderCopyOfTheSessionDoesNotTakeItAway() throws {
        let kept = try Kept(Self.session([Self.source("ecu.csv"), Self.source("can.csv")]))
        defer { kept.forget() }
        var held = try #require(kept.entry)
        try kept.lineUp(as: Self.byRPM)
        let latest = try #require(kept.entry)
        #expect(latest.takingFigures(from: held).furtherFiles == latest.furtherFiles)
        #expect(latest.takingLaps(from: held).furtherFiles == latest.furtherFiles)
        held.notes = "Windy"
        #expect(held.keepingLineUps(of: latest).furtherFiles == latest.furtherFiles)
        // Taking the other logger off is that window's to do.
        held.furtherFiles.removeLast()
        #expect(held.keepingLineUps(of: latest).furtherFiles == [Self.source("ecu.csv", Self.byRPM)])
    }
}
