import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// An edit of a session whose configuration may have it timed by another line (#983, #934): what is written at
/// once, and that the last configuration chosen is the one it ends with.
@Suite("Configurations chosen one after another (#934)", .serialized)
@MainActor
struct ConfigurationChoicesTests {
    let files = FileTimingTests()
    let choices = ConfigurationChoices()

    /// As the app files a session: read again by its new line, and written with it.
    func file(_ id: UUID, under configuration: String?, during: () throws -> Void = {}) async {
        let (logbook, tracks) = (files.logbook, files.tracks)
        let writer = LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { tracks })
        try? during()
        await writer.write(
            id, keepingModified: false, withLaps: true, also: { $0.configuration = configuration },
            { entry, mappings, tracks in
                LogbookReferences.file(&entry, underConfiguration: configuration, through: mappings, tracks: tracks)
            })
    }

    /// As the app saves an edited session.
    func save(_ edited: LogbookEntry, during: @escaping () throws -> Void = {}) throws {
        let latest = try #require(files.logbook.entry(id: edited.id))
        let fields = choices.take(edited, over: latest) { await file(latest.id, under: $0, during: during) }
        if let fields { try files.logbook.save(fields) }
    }

    /// Two configurations with a line each, and a session timed by the usual layout's.
    func session() async throws -> LogbookEntry {
        try files.save(line: try FileTimingTests.line(at: 20))
        try files.save("Club", line: try FileTimingTests.line(at: 60))
        try files.save("Long", line: try FileTimingTests.line(at: 100))
        let entry = try await files.add(files.lapless())
        try #require(entry.lapTiming?.source == .circuit)
        return try #require(files.logbook.entry(id: entry.id))
    }

    /// Another logger lined up while a window held the session (#936): what the window saves leaves it so, and no
    /// window lines one up by saving a session.
    @Test(arguments: [false, true])
    func anEditOfAnOlderCopyLeavesALoggerLinedUp(isRuns: Bool) throws {
        let ecu = LogbookEntry.SourceFile(path: "/logs/ecu.csv", contentHash: "ecu", byteCount: 1, importerID: "x")
        var held = LogbookEntry(file: .init(path: "/logs/gps.csv", contentHash: "gps", byteCount: 1, importerID: "x"))
        held.furtherFiles = [ecu]
        if isRuns {
            held.runLines = RunLines(start: try FileTimingTests.line(at: 20), finish: try FileTimingTests.line(at: 60))
        }
        var latest = held
        latest.furtherFiles[0].lineUp = LoggerLineUp(offset: 17.5, origin: .byHand)
        held.notes = "Windy"
        let written = try #require(choices.take(held, over: latest) { _ in })
        #expect(written.notes == "Windy" && written.furtherFiles == latest.furtherFiles)
        var other = latest
        other.furtherFiles[0].lineUp = nil
        #expect(choices.take(other, over: latest) { _ in }?.furtherFiles == latest.furtherFiles)
    }

    @Test func theLastOneChosenWinsAndNothingElseIsLost() async throws {
        defer { files.forget() }
        let entry = try await session()
        var club = entry
        club.configuration = "Club"
        club.notes = "Windy"
        // While the file is read for Club: Long is chosen, by a window that has the session as it was, and its
        // driver is typed.
        try save(club) {
            guard choices.configuration(of: entry) == "Club" else { return }
            var long = try #require(files.logbook.entry(id: entry.id))
            #expect(long.notes == "Windy" && long.configuration == nil, "the notes at once")
            long.configuration = "Long"
            try save(long)
            var driver = try #require(files.logbook.entry(id: entry.id))
            driver.driver = "Sam"
            try save(driver)
            #expect(choices.configuration(of: entry) == "Long", "an edit of another field chooses none")
        }
        #expect(choices.isFiling(entry.id) && choices.configuration(of: entry) == "Club")
        await choices.finished()
        let kept = try #require(files.logbook.entry(id: entry.id))
        #expect(kept.configuration == "Long" && kept.lapTiming?.configuration == "Long")
        #expect(kept.notes == "Windy" && kept.driver == "Sam" && !choices.isFiling(entry.id))
        #expect(try kept.timesLapsAlike(files.read(kept)))
    }

    /// Back to what the session is still filed under: the reading under way does not win.
    @Test func chosenBackWhileItIsReadItEndsWhereItWas() async throws {
        defer { files.forget() }
        let entry = try await session()
        choices.choose("Club", for: entry.id) { configuration in
            await file(entry.id, under: configuration) {
                if configuration == "Club" { choices.choose(nil, for: entry.id) { _ in Issue.record("a second turn") } }
            }
        }
        await choices.finished()
        let kept = try #require(files.logbook.entry(id: entry.id))
        #expect(kept.configuration == nil && kept.laps == entry.laps && kept.lapTiming == entry.lapTiming)
    }

    /// One timed by its file is written whole and at once, its configuration too.
    @Test func whatNoLineTimesIsWrittenAtOnce() async throws {
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        entry.configuration = "Club"
        entry.notes = "Windy"
        try save(entry)
        #expect(!choices.isFiling(entry.id))
        let kept = try #require(files.logbook.entry(id: entry.id))
        #expect(kept.configuration == "Club" && kept.notes == "Windy")
    }
}
