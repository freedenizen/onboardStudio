import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #936 through the files: the Logbook reads a session with the channels only its lined-up logger has, and its kept
/// figures and every video without them. The pair is the invented one of Line Up with…, whose ECU's second 0 is the
/// logger's second 17.5; here the ECU calls its second column Sump.
@Suite("The Logbook reads a session's other loggers (#936)")
struct LoggerReadingFilesTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "loggers-\(UUID().uuidString)")
    static let sump = ChannelRole.aux("Sump")

    static func fixture(_ name: String) throws -> String {
        let folder = CornerExportsTests.fixture.deletingLastPathComponent().appending(path: ".line-up")
        return try String(contentsOf: folder.appending(path: name), encoding: .utf8)
    }

    func write(_ text: String, as name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// The session, with the ECU's file kept with it and lined up as the app would line it up.
    func session(ecu change: (String) -> String = { $0 }) throws -> LogbookEntry {
        let own = try write(Self.fixture("line-up-logger.csv"), as: "gps.csv")
        let ecu = try write(
            change(Self.fixture("line-up-ecu.csv").replacing("RPM,Throttle", with: "RPM,Sump")), as: "ecu.csv")
        let read = try FormatDetector.importSession(at: own)
        var entry = try LogbookEntry.make(
            session: read, file: own, importerID: "racerender-csv", circuitID: nil, car: "Red")
        let match = try #require(DataAlignment.align(FormatDetector.importSession(at: ecu), to: read))
        var further = try ProjectLogbook.furtherFile(at: ecu, importerID: nil)
        further.lineUp = LoggerLineUp(match)
        try #require(further.lineUp != nil)
        try #require(abs(match.offset - 17.5) < 0.05)
        entry.furtherFiles = [further]
        return entry
    }

    static func mappings(_ rows: [String: AttributeMapping] = [:], _ processing: DataProcessing = .init())
        -> LogbookMappings
    {
        LogbookMappings(
            allSessions: .init(), processing: .init(),
            cars: [Car(name: "Red", attributeMappings: AttributeMappingTable(rows), processing: processing)])
    }

    static func load(_ entry: LogbookEntry, _ mappings: LogbookMappings = mappings()) throws -> TelemetrySession {
        try #require(LogbookReferences.load(entry, through: mappings, tracks: nil))
    }

    // MARK: - The channels

    @Test func theChannelItLacksIsReadAtItsMomentsAndTheRestIsTheSessions() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session()
        let read = try Self.load(entry)
        #expect(read.joinedRoles == [Self.sump])
        // The ECU's column is the logger's throttle under another name, so the two agree wherever both were on.
        let (sump, throttle) = try (#require(read[Self.sump]), #require(read[.throttle]))
        #expect(abs(try #require(sump.firstTime) - 17.5) < 0.05)
        for time in stride(from: 20.0, through: 75, by: 5) {
            #expect(abs(try #require(sump.value(at: time)) - #require(throttle.value(at: time))) < 1)
        }
        var alone = entry
        alone.furtherFiles[0].lineUp = nil
        let own = try Self.load(alone)
        #expect(own.joinedRoles.isEmpty && own.readingKey.isEmpty)
        #expect(read.channels.filter { $0.key != Self.sump } == own.channels)
        #expect(read.laps == own.laps && read.timeRange == own.timeRange && read.sectors == own.sectors)
    }

    @Test func theCarsMappingAndProcessingReachBothFiles() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session()
        let rows = [
            // Only the ECU has the one column, and only the logger the other.
            ChannelRole.oilPressure.identifier: AttributeMapping(source: "sump"),
            ChannelRole.speed.identifier: AttributeMapping(source: "MPH", sourceUnit: "km/h"),
        ]
        let field = CalculatedFieldSpec(name: "half", expression: "oilPressure / 2", unit: "")
        let mappings = Self.mappings(rows, DataProcessing(resampleHertz: 5, calculatedFields: [field]))
        let read = try Self.load(entry, mappings)
        let oil = try #require(read[.oilPressure])
        #expect(read.joinedRoles.contains(.oilPressure) && read.mappedByUser.contains(.oilPressure))
        #expect(abs(try #require(oil.sampleRate) - 5) < 0.1)
        let half = try #require(read[.aux("half")]?.value(at: 40))
        #expect(abs(try half - #require(oil.value(at: 40)) / 2) < 1e-9)
        #expect(read.readingKey == mappings.reading(for: entry).key)
    }

    // MARK: - A file that cannot be read

    @Test func withoutItsFileTheSessionIsReadAndIsDueAgainOnceItIsBack() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try session()
        entry.furtherFiles[0].bookmark = nil
        let ecu = directory.appending(path: "ecu.csv")
        let away = directory.appending(path: "away.csv")
        try FileManager.default.moveItem(at: ecu, to: away)
        let reading = Self.mappings().reading(for: entry)
        let read = try Self.load(entry)
        #expect(read.joinedRoles.isEmpty && read[.rpm] != nil)
        // Held as what the Logbook would read now, so nobody reads it over and over.
        #expect(read.readingKey == reading.key && !LogbookReferences.hasLoggerBack(read, of: reading))
        try FileManager.default.moveItem(at: away, to: ecu)
        #expect(LogbookReferences.hasLoggerBack(read, of: reading))
        let again = try Self.load(entry)
        #expect(again.joinedRoles == [Self.sump] && !LogbookReferences.hasLoggerBack(again, of: reading))
    }

    @Test func aFileThatIsNoLogAddsNothing() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session()
        try Data([0, 1, 2]).write(to: directory.appending(path: "ecu.csv"))
        let read = try Self.load(entry)
        #expect(read.joinedRoles.isEmpty && read.loggersNotFound.isEmpty && read[.rpm] != nil)
    }

    // MARK: - What stays the session's own

    /// An ECU that has a G meter: a session whose own file has none has no grip to keep, whoever holds it with one.
    @Test func noKeptFigureIsOfTheOtherLogger() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try session { text in
            text.components(separatedBy: "\n").enumerated().map { index, line in
                if line.hasPrefix("Time") { return line + ",lateral_g,longitudinal_g" }
                guard line.contains(","), !line.hasPrefix("#") else { return line }
                let angle = Double(index) / 9
                return line + String(format: ",%.3f,%.3f", cos(angle), sin(angle) * 0.8)
            }.joined(separator: "\n")
        }
        let held = try Self.load(entry)
        try #require(held.joinedRoles.isSuperset(of: [.lateralG, .longitudinalG]))
        #expect(held[.gripUsed] != nil, "shown all the same")
        let mappings = Self.mappings()
        (entry.gripMeasurement, entry.grip) = (0, nil)
        var fromFile = entry
        #expect(LogbookReferences.readWhatIsMissing(of: &entry, held: held, through: mappings) == .read)
        #expect(LogbookReferences.readWhatIsMissing(of: &fromFile, held: nil, through: mappings) == .read)
        #expect(entry == fromFile && entry.grip == nil && !entry.needsGripReading)
        let timed = LogbookReferences.loadTimed(entry, through: mappings, tracks: nil)
        #expect(timed?.session.joinedRoles.isEmpty == true)
        #expect(mappings.due(in: [entry]).isEmpty)
    }

    /// One in memory is read from instead of the file, but not when it has another logger's channels.
    @Test(arguments: [true, false]) func aSessionInMemoryIsUsedOnlyWhenItIsItsOwnFiles(linedUp: Bool) throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try session()
        if !linedUp { entry.furtherFiles[0].lineUp = nil }
        var held = try Self.load(entry)
        // Told from the file, which has positions, by having no word on them.
        try #require(held.gpsQuality != nil)
        held.gpsQuality = nil
        entry.gpsMeasurement = 0
        #expect(LogbookReferences.readWhatIsMissing(of: &entry, held: held, through: Self.mappings()) == .read)
        #expect((entry.gps == nil) == !linedUp)
    }

    @Test func aLapInAVideoIsOfTheSessionsOwnFile() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session()
        let logbook = Logbook(directory: directory.appending(path: "Logbook"))
        try logbook.save(entry)
        var settings = DataInputSettings()
        (settings.logbookMapping, settings.followsLogbookLaps) = (AttributeMappingTable(), true)
        settings.followsLogbookProcessing = true
        let input = Input(label: "GPS", source: MediaReference(path: entry.file.path), kind: .data(settings))
        let reading = try #require(LogbookLapReading(of: entry, for: input, in: logbook, allSessions: .init()))
        #expect(reading.reading == .asInTheFile)
        let mappings = logbook.mappings(allSessions: .init(), processing: .init())
        #expect(!mappings.reading(for: entry).loggers.isEmpty)
        let session = LogbookReferences.loadForVideo(entry, as: mappings.reading(for: entry), numberedChannels: false)
        #expect(session?.joinedRoles.isEmpty == true)
    }

    // MARK: - From the command line

    /// `onboard coach gps.csv` reads the session as the Logbook has it, its other logger's file still as a file.
    @Test func aFileThatIsASessionIsReadWithItsLoggers() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session()
        let logbook = Logbook(directory: directory.appending(path: "Logbook"))
        try logbook.save(entry)
        let own = directory.appending(path: "gps.csv")
        let reading = LogbookReferences.readingInForce(forFileAt: own, in: logbook)
        var session = try FormatDetector.importSession(at: own)
        LogbookReferences.joinLoggers(of: reading, to: &session)
        #expect(session.joinedRoles == [Self.sump])
        let ecu = LogbookReferences.readingInForce(forFileAt: directory.appending(path: "ecu.csv"), in: logbook)
        #expect(ecu == .asInTheFile)
    }
}
