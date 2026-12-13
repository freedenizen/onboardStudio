import Foundation
import Testing

@testable import ProjectModel

/// #841: a session's other loggers, kept on its entry. An entry saved before them means what it
/// meant — one file — and taking one off is an edit of the Logbook's Undo.
@Suite("A session's other loggers (#841)", .serialized)
struct LogbookFurtherFilesTests {
    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "further-\(UUID().uuidString)"))
    }

    func source(_ name: String) -> LogbookEntry.SourceFile {
        .init(path: "/logs/\(name)", contentHash: "hash-\(name)", byteCount: 10, importerID: "racechrono-csv")
    }

    /// The keys a logbook entry was written with before #841, as a build of v0.40 wrote them.
    static let entryBefore841 = """
        {
          "id" : "6F9619FF-8B86-D011-B42D-00C04FC964FF",
          "file" : {
            "path" : "/logs/gps.csv", "contentHash" : "abc", "byteCount" : 12, "importerID" : "racechrono-csv"
          },
          "car" : "GR86", "driver" : "", "laps" : [], "notes" : "", "tags" : [], "projects" : [], "exports" : [],
          "corners" : [], "added" : "2026-03-14T10:00:00Z", "modified" : "2026-03-14T10:00:00Z"
        }
        """

    @Test func anEntrySavedBeforeHasItsOneFile() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let entry = try decoder.decode(LogbookEntry.self, from: Data(Self.entryBefore841.utf8))
        #expect(entry.furtherFiles.isEmpty)
        #expect(entry.file.path == "/logs/gps.csv" && entry.car == "GR86")
        // Written again, it reads the same, the new key now present and empty.
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try logbook.save(entry)
        let text = try String(contentsOf: logbook.url(for: entry.id), encoding: .utf8)
        #expect(text.contains("\"furtherFiles\" : ["))
        #expect(logbook.entry(id: entry.id)?.furtherFiles.isEmpty == true)
    }

    @Test func aDataInputSavedBeforeJoinedNoSession() throws {
        let json = #"{ "importerID" : null, "logbookEntryID" : "6F9619FF-8B86-D011-B42D-00C04FC964FF" }"#
        let settings = try JSONDecoder().decode(DataInputSettings.self, from: Data(json.utf8))
        #expect(settings.joinedLogbookEntryID == nil)
        #expect(settings.logbookEntryID != nil)
        var joined = DataInputSettings()
        joined.joinedLogbookEntryID = UUID()
        let again = try JSONDecoder().decode(DataInputSettings.self, from: JSONEncoder().encode(joined))
        #expect(again.joinedLogbookEntryID == joined.joinedLogbookEntryID)
    }

    @Test func aLoggerIsKeptOnceAndFoundByItsBytes() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = LogbookEntry(file: source("gps.csv"))
        try logbook.save(entry)
        try logbook.addFurtherFile(source("ecu.csv"), to: entry.id)
        try logbook.addFurtherFile(source("ecu.csv"), to: entry.id)
        try logbook.addFurtherFile(source("gps.csv"), to: entry.id)
        #expect(logbook.entry(id: entry.id)?.furtherFiles.map(\.contentHash) == ["hash-ecu.csv"])
        #expect(logbook.entry(forContentHash: "hash-ecu.csv")?.id == entry.id)
        #expect(logbook.entry(forContentHash: "hash-gps.csv")?.id == entry.id)
        #expect(logbook.entries().count == 1)
        #expect(try logbook.addFurtherFile(source("x.csv"), to: UUID()) == nil, "no such session")
    }

    @Test func aLoggerIsFoundAgainByItsPathOrItsName() {
        var entry = LogbookEntry(file: source("gps.csv"))
        entry.furtherFiles = [source("ecu.csv"), source("can.csv")]
        #expect(entry.furtherFile(for: URL(fileURLWithPath: "/logs/can.csv"))?.contentHash == "hash-can.csv")
        #expect(entry.furtherFile(for: URL(fileURLWithPath: "/moved/ecu.csv"))?.contentHash == "hash-ecu.csv")
        #expect(entry.furtherFile(for: URL(fileURLWithPath: "/logs/gps.csv")) == nil, "the session's own file")
    }

    /// Taking a logger off a session is one step of the Logbook's Undo (#454), named for the file.
    @Test func takingALoggerOffIsUndone() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var entry = LogbookEntry(file: source("gps.csv"))
        entry.furtherFiles = [source("ecu.csv")]
        try logbook.save(entry)

        let before = logbook.snapshot()
        try logbook.removeFurtherFile(contentHash: "hash-ecu.csv", from: entry.id)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        #expect(logbook.entry(id: entry.id)?.furtherFiles.isEmpty == true)
        // The name the Logbook's Edit menu reads, from the session before and after.
        let without = try #require(logbook.entry(id: entry.id))
        #expect(LogbookEditName.of(entry, without) == "Remove ecu.csv from Session")

        try logbook.apply(change.reversed)
        #expect(logbook.entry(id: entry.id)?.furtherFiles.map(\.contentHash) == ["hash-ecu.csv"], "undone")
        try logbook.apply(change)
        #expect(logbook.entry(id: entry.id)?.furtherFiles.isEmpty == true, "redone")
    }
}
