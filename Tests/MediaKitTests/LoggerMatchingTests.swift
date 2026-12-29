import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #936: another logger's file added to a session of the Logbook, and lined up with it by itself or by a channel the
/// driver chooses. The pair is the invented one of Line Up with…, whose ECU's second 0 is the logger's second 17.5.
@Suite("Adding a logger's file to a session and lining it up (#936)")
struct LoggerMatchingTests {
    let files = LoggerReadingFilesTests()
    private var ecu: URL { files.directory.appending(path: "ecu.csv") }

    /// A Logbook with the GPS logger's session, and the ECU's file beside it with `change` made to it.
    private func logbook(ecu change: (String) -> String = { $0 }) throws -> (Logbook, LogbookEntry) {
        let own = try files.write(LoggerReadingFilesTests.fixture("line-up-logger.csv"), as: "gps.csv")
        _ = try files.write(change(LoggerReadingFilesTests.fixture("line-up-ecu.csv")), as: "ecu.csv")
        let entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: own), file: own, importerID: "racerender-csv", circuitID: nil)
        let logbook = Logbook(directory: files.directory.appending(path: "Logbook"))
        try logbook.save(entry)
        return (logbook, entry)
    }

    private func remove() { try? FileManager.default.removeItem(at: files.directory) }

    private func add(_ url: URL, to entry: LogbookEntry, in logbook: Logbook) throws -> ProjectLogbook.LoggerToAdd {
        let mappings = LoggerReadingFilesTests.mappings()
        return try ProjectLogbook.loggerToAdd(
            at: url, to: entry, session: LogbookReferences.load(entry, through: mappings, tracks: nil),
            as: mappings.reading(for: entry), logbook: logbook)
    }

    // MARK: - On adding

    @Test func aFileThatMatchesIsLinedUpAsItIsAddedAndReadFromThenOn() throws {
        defer { remove() }
        let (logbook, entry) = try logbook { $0.replacing("RPM,Throttle", with: "RPM,Sump") }
        let added = try add(ecu, to: entry, in: logbook)
        let lineUp = try #require(added.outcome.lineUp)
        #expect(added.file.lineUp == lineUp && abs(lineUp.offset - 17.5) < 0.05)
        guard case .match(role: "rpm", let score) = lineUp.origin else { throw LoggerProblem.origin(lineUp.origin) }
        #expect(score > 0.97)
        let kept = try #require(try logbook.addFurtherFile(added.file, to: entry.id))
        #expect(kept.linedUpFiles == [added.file])
        #expect(try LoggerReadingFilesTests.load(kept).joinedRoles == [LoggerReadingFilesTests.sump])
        #expect(
            added.file.lineUpWords(after: added.outcome)
                == "Lined up by RPM (match \(String(format: "%.2f", score))). The channels only it has are read with "
                + "this session.")
    }

    @Test func aFileOfAnotherDriveIsKeptAndNotLinedUp() throws {
        defer { remove() }
        // Revs of its own, as long as the ECU's.
        let (logbook, entry) = try logbook { text in
            let head = text.split(separator: "\n").prefix(3).joined(separator: "\n")
            let rows = (0..<1200).map { index -> String in
                let time = Double(index) / 20
                let revs = 4500 + 1500 * sin(time / 2.1) + 1100 * sin(time / 0.9 + 2) + 500 * sin(time / 0.37)
                return String(format: "00:00:%05.2f,%.0f,50", time, revs)
            }
            return head + "\n" + rows.joined(separator: "\n") + "\n"
        }
        let added = try add(ecu, to: entry, in: logbook)
        guard case .noClearMatch("rpm", _) = added.outcome else { throw LoggerProblem.outcome(added.outcome) }
        #expect(added.file.lineUp == nil)
        let words = added.file.lineUpWords(after: added.outcome)
        #expect(words.hasPrefix("Not lined up, so nothing is read from it. No match by RPM is clear enough"))
        let kept = try #require(try logbook.addFurtherFile(added.file, to: entry.id))
        #expect(kept.linedUpFiles.isEmpty && kept.furtherFiles.count == 1)
        #expect(try LoggerReadingFilesTests.load(kept).joinedRoles.isEmpty)
    }

    @Test func withoutTheSessionsOwnFileItIsKeptAllTheSame() throws {
        defer { remove() }
        let (logbook, entry) = try logbook()
        let added = try ProjectLogbook.loggerToAdd(
            at: ecu, to: entry, session: nil, as: .asInTheFile, logbook: logbook)
        #expect(added.outcome == .sessionNotRead && added.file.lineUp == nil)
    }

    @Test func aFileThatIsNotAnotherLoggersOfThisDriveIsRefused() throws {
        defer { remove() }
        let (logbook, entry) = try logbook()
        func refusal(_ url: URL, _ entry: LogbookEntry) -> ProjectLogbook.LoggerRefusal? {
            do { _ = try add(url, to: entry, in: logbook) } catch { return error as? ProjectLogbook.LoggerRefusal }
            return nil
        }
        #expect(refusal(files.directory.appending(path: "gps.csv"), entry) == .isTheSessions)
        let noLog = files.directory.appending(path: "notes.csv")
        try Data([0, 1, 2]).write(to: noLog)
        #expect(refusal(noLog, entry) == .notRead)
        #expect(refusal(files.directory.appending(path: "gone.csv"), entry) == .notRead)

        // The ECU's file as another session's logger, then as a session of its own.
        let otherFile = try files.write(LoggerReadingFilesTests.fixture("line-up-logger.csv") + "\n", as: "other.csv")
        var other = try LogbookEntry.make(
            session: FormatDetector.importSession(at: otherFile), file: otherFile, importerID: "racerender-csv",
            circuitID: nil)
        other.furtherFiles = [try ProjectLogbook.furtherFile(at: ecu, importerID: nil)]
        try logbook.save(other)
        guard case .isKeptWith(let session)? = refusal(ecu, entry) else { throw LoggerProblem.notRefused }
        #expect(session.id == other.id)
        // It is on this session as well: said of this one.
        #expect(refusal(ecu, other) == .isKeptAlready)
        try logbook.remove(id: other.id)
        other = try LogbookEntry.make(
            session: FormatDetector.importSession(at: ecu), file: ecu, importerID: "racerender-csv", circuitID: nil)
        try logbook.save(other)
        guard case .isASession(let session)? = refusal(ecu, entry) else { throw LoggerProblem.notRefused }
        #expect(session.id == other.id)
    }

    // MARK: - By a channel

    @Test func theChannelsOfferedAreTheSessionsOwn() throws {
        defer { remove() }
        // The one shares RPM with the session, the other only what the first has beside it.
        let (logbook, entry) = try logbook { $0.replacing("RPM,Throttle", with: "RPM,Sump") }
        let added = try add(ecu, to: entry, in: logbook)
        let kept = try #require(try logbook.addFurtherFile(added.file, to: entry.id))
        let reading = LoggerReadingFilesTests.mappings().reading(for: kept)
        let session = try LoggerReadingFilesTests.load(kept)
        try #require(session[LoggerReadingFilesTests.sump] != nil)
        guard case .read(let logger) = LogbookReferences.logger(added.file, as: reading) else {
            throw LoggerProblem.notRead
        }
        let matching = LoggerMatching(session: session, logger: logger)
        #expect(matching.roles == [.rpm])
        #expect(matching.by(.rpm).lineUp == added.file.lineUp, "lined up again just the same")
    }

    @Test func twoSecondsAreTooLittle() throws {
        let folder = CornerExportsTests.fixture.deletingLastPathComponent()
        let (first, second) = try (
            FormatDetector.importSession(at: folder.appending(path: "racechrono-v3.csv")),
            FormatDetector.importSession(at: folder.appending(path: "racechrono-v3-noisy.csv"))
        )
        let matching = LoggerMatching(session: first, logger: second)
        #expect(matching.unasked().lineUp == nil && matching.unasked().reason != nil)
        guard case .tooLittle("rpm", let shared, let needed) = matching.by(.rpm) else {
            throw LoggerProblem.outcome(matching.by(.rpm))
        }
        #expect(shared < 3 && needed == 20)
        #expect(
            matching.by(.rpm).reason
                == "The files share only \(String(format: "%.1f", shared)) s of RPM, and a match needs 20 s.")
    }

    @Test func aLineUpThatStaysSaysWhyTheTryChangedNothing() {
        var file = LogbookEntry.SourceFile(
            path: "/a/ecu.csv", bookmark: nil, contentHash: "e", byteCount: 1, importerID: "x")
        #expect(file.lineUpWords() == "Not lined up, so nothing is read from it.")
        file.lineUp = LoggerLineUp(offset: 3, origin: .byHand)
        #expect(file.lineUpWords() == "Lined up by hand. The channels only it has are read with this session.")
        #expect(
            file.lineUpWords(after: .noClearMatch(role: "aux:Boost", score: 0.4))
                == "Lined up by hand. The channels only it has are read with this session. No match by Boost is clear "
                + "enough (best 0.40).")
    }

    // MARK: - In the Attributes window

    @Test func theColumnsOfferedAreThoseOfBothFiles() throws {
        defer { remove() }
        _ = try logbook { $0.replacing("RPM,Throttle", with: "RPM,OilPressure") }
        let own = try FormatDetector.importSession(at: files.directory.appending(path: "gps.csv"))
        var columns = AttributeColumns(measuring: own)
        let before = columns
        columns.add(AttributeColumns(measuringLogger: try FormatDetector.importSession(at: ecu), named: "ecu.csv"))
        #expect(columns.columns == before.columns + ["OilPressure"])
        #expect(columns.details["OilPressure"]?.hasSuffix("ecu.csv") == true)
        #expect(columns.details["RPM"] == before.details["RPM"], "the session's own")
        let gained = columns.supplied.subtracting(before.supplied)
        #expect(gained.count == 1 && gained.allSatisfy { columns.sources[$0.identifier] == "OilPressure" })
    }
}

private enum LoggerProblem: Error {
    case origin(LoggerLineUp.Origin)
    case outcome(LoggerMatching.Outcome)
    case notRefused
    case notRead
}
