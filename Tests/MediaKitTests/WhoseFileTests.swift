import Foundation
import Importers
import ProjectModel
import Testing

@testable import MediaKit

/// #841: a data file added to a project that has data already is asked about — another logger of
/// this session, a new session, or another logger of a session the Logbook has — and filed as the
/// user answered. A second logger kept on a session adds nothing to any count.
@Suite("Whose a data file is (#841)", .serialized)
struct WhoseFileTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    /// The GPS logger's file, and a second file of the same car that is not the same drive by the
    /// Logbook's numbers (#465): the one the UI test answers *This Session* for.
    static let first = "racechrono-v3.csv"
    static let second = "racechrono-v3-noisy.csv"

    func fixture(_ name: String) -> URL { Self.fixtures.appending(path: name) }

    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "whose-\(UUID().uuidString)"))
    }

    /// The project's first data file, entered as it always was.
    func enterFirst(into logbook: Logbook, car: String = "GR86") throws -> LogbookEntry {
        let url = fixture(Self.first)
        let request = ProjectLogbook.Request(url: url, session: try FormatDetector.importSession(at: url), car: car)
        let filing = try ProjectLogbook.file(request, as: nil, thisSession: nil, into: logbook)
        guard case .entered(let enrolment) = filing else {
            Issue.record("the first file was not entered as a session")
            throw CancellationError()
        }
        #expect(enrolment.isNew)
        return enrolment.entry
    }

    func request(for name: String, car: String = "") throws -> ProjectLogbook.Request {
        let url = fixture(name)
        return ProjectLogbook.Request(url: url, session: try FormatDetector.importSession(at: url), car: car)
    }

    // MARK: - Whether to ask

    @Test func theFirstDataFileOfAProjectIsNotAskedAbout() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let reading = try ProjectLogbook.read(fixture(Self.first), logbook: logbook)
        #expect(reading.known == nil && reading.session != nil)
        #expect(!ProjectLogbook.asks(about: reading, projectHasData: false))
        #expect(ProjectLogbook.asks(about: reading, projectHasData: true))
    }

    @Test func aFileTheLogbookKnowsIsNotAskedAbout() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = try enterFirst(into: logbook)
        // The same bytes.
        let same = try ProjectLogbook.read(fixture(Self.first), logbook: logbook)
        #expect(same.known?.id == entry.id)
        #expect(!ProjectLogbook.asks(about: same, projectHasData: true))
        // A second logger is asked about, being no file and no drive the Logbook has.
        let second = try ProjectLogbook.read(fixture(Self.second), logbook: logbook)
        #expect(second.known == nil, "the second fixture was taken for the first's drive")
        #expect(ProjectLogbook.asks(about: second, projectHasData: true))
        // Kept on the session, it is known from then on: added again, it is not asked about.
        _ = try ProjectLogbook.file(
            try request(for: Self.second), as: .thisSession, thisSession: entry.id, into: logbook)
        let again = try ProjectLogbook.read(fixture(Self.second), logbook: logbook)
        #expect(again.known?.id == entry.id)
        #expect(!ProjectLogbook.asks(about: again, projectHasData: true))
    }

    /// The same drive from another export (#465) is found, not asked about.
    @Test func theSameDriveFromAnotherExportIsNotAskedAbout() throws {
        let logbook = temporaryLogbook()
        let folder = FileManager.default.temporaryDirectory.appending(path: "whose-twin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            try? FileManager.default.removeItem(at: folder)
        }
        let entry = try enterFirst(into: logbook)
        // The same samples with a byte changed in a comment-free way: the same drive, other bytes.
        let twin = folder.appending(path: "twin.csv")
        let text = try String(contentsOf: fixture(Self.first), encoding: .utf8)
        try (text + "\n").write(to: twin, atomically: true, encoding: .utf8)
        let reading = try ProjectLogbook.read(twin, logbook: logbook)
        #expect(reading.known?.id == entry.id)
        #expect(!ProjectLogbook.asks(about: reading, projectHasData: true))
    }

    @Test func aFileThatCannotBeReadIsNotAskedAbout() throws {
        let logbook = temporaryLogbook()
        let file = FileManager.default.temporaryDirectory.appending(path: "whose-\(UUID().uuidString).csv")
        try "not,telemetry\n1,2\n".write(to: file, atomically: true, encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            try? FileManager.default.removeItem(at: file)
        }
        let reading = try ProjectLogbook.read(file, logbook: logbook)
        #expect(!ProjectLogbook.asks(about: reading, projectHasData: true))
    }

    // MARK: - What is proposed

    @Test func theSessionIsProposedWhenTheClocksOverlapAndANewOneWhenTheyDoNot() {
        #expect(WhoseFile.proposal(file: 100...200, first: 150...400) == .thisSession)
        #expect(WhoseFile.proposal(file: 100...200, first: 200...400) == .thisSession, "touching counts")
        #expect(WhoseFile.proposal(file: 100...200, first: 300...400) == .newSession)
        #expect(WhoseFile.proposal(file: nil, first: 300...400) == .newSession, "no clock, no guess")
        #expect(WhoseFile.proposal(file: 100...200, first: nil) == .newSession)
    }

    @Test func logsThatRanTogetherOverlapByTheirClocks() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        // Two synthetic logs of one car that ran at the same time.
        let gps = try ProjectLogbook.read(fixture("racechrono-v3-noisy.csv"), logbook: logbook)
        let can = try ProjectLogbook.read(fixture("racechrono-v3-canbus.csv"), logbook: logbook)
        #expect(gps.clock != nil && can.clock != nil)
        #expect(WhoseFile.proposal(file: can.clock, first: gps.clock) == .thisSession)
        // The UI test's pair ran months apart: a new session is proposed, and the user decides.
        let first = try ProjectLogbook.read(fixture(Self.first), logbook: logbook)
        let second = try ProjectLogbook.read(fixture(Self.second), logbook: logbook)
        #expect(WhoseFile.proposal(file: second.clock, first: first.clock) == .newSession)
    }

    @Test func theSameDaysSessionsAreOfferedFirstNearestFirst() throws {
        let morning = Date(timeIntervalSince1970: 1_699_948_800)  // 08:00 UTC
        func entry(_ name: String, at date: Date) -> LogbookEntry {
            LogbookEntry(
                file: .init(path: "/\(name).csv", contentHash: name, byteCount: 1, importerID: "x"), date: date)
        }
        let early = entry("early", at: morning)
        let late = entry("late", at: morning.addingTimeInterval(4 * 3600))
        let yesterday = entry("yesterday", at: morning.addingTimeInterval(-86_400))
        let lastMonth = entry("lastMonth", at: morning.addingTimeInterval(-30 * 86_400))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let offered = WhoseFile.sessions(
            near: morning.addingTimeInterval(3 * 3600), in: [lastMonth, early, yesterday, late], calendar: calendar)
        #expect(offered.sameDay.map(\.id) == [late.id, early.id])
        #expect(offered.others.map(\.id) == [yesterday.id, lastMonth.id])
        let undated = WhoseFile.sessions(near: nil, in: [lastMonth, early], calendar: calendar)
        #expect(undated.sameDay.isEmpty && undated.others.map(\.id) == [early.id, lastMonth.id])
    }

    // MARK: - How it is filed

    @Test func thisSessionAddsNoSessionAndChangesNoFigure() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = try enterFirst(into: logbook)
        let before = try #require(logbook.entry(id: entry.id))
        let days = logbook.days()

        let filing = try ProjectLogbook.file(
            try request(for: Self.second, car: "Another Car"), as: .thisSession, thisSession: entry.id, into: logbook)
        guard case .joined(let joined, let isNew) = filing, isNew else {
            Issue.record("the second logger was entered as a session")
            return
        }
        #expect(joined.id == entry.id)
        #expect(logbook.entries().count == 1, "the Logbook lists one session")
        #expect(logbook.days().map(\.id) == days.map(\.id), "no day of its own")
        let after = try #require(logbook.entry(id: entry.id))
        #expect(after.furtherFiles.map { URL(fileURLWithPath: $0.path).lastPathComponent } == [Self.second])
        #expect(after.furtherFiles.first?.contentHash == (try LogbookEntry.hash(of: fixture(Self.second))).hex)
        // Its own file's numbers, and nothing else: no laps, no best, no grip, no distance, no car.
        #expect(after.file == before.file)
        #expect(after.laps == before.laps && after.bestLap == before.bestLap)
        #expect(after.distanceMeters == before.distanceMeters && after.durationSeconds == before.durationSeconds)
        #expect(after.grip == before.grip && after.car == before.car)
        // Kept once, however often it is answered.
        _ = try ProjectLogbook.file(
            try request(for: Self.second), as: .thisSession, thisSession: entry.id, into: logbook)
        #expect(logbook.entry(id: entry.id)?.furtherFiles.count == 1)
    }

    @Test func aNewSessionIsEnteredUnderTheCarTheQuestionShowed() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        _ = try enterFirst(into: logbook, car: "GR86")

        let filing = try ProjectLogbook.file(
            try request(for: Self.second), as: .newSession(car: "Miata"), thisSession: nil, into: logbook)
        guard case .entered(let enrolment) = filing else {
            Issue.record("a new session was not entered")
            return
        }
        #expect(enrolment.isNew)
        #expect(logbook.entries().count == 2)
        #expect(enrolment.entry.car == "Miata")
    }

    /// A car left blank in the question is none: not the car of the last session at the circuit,
    /// which the user was never shown (the walk that found #841).
    @Test func aNewSessionWithNoCarChosenTakesNoOtherSessionsCar() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let url = fixture(Self.first)
        let session = try FormatDetector.importSession(at: url)
        let circuit = "Q-fixture"
        _ = try ProjectLogbook.enter(.init(url: url, session: session, circuitID: circuit, car: "GR86"), into: logbook)
        var second = try request(for: Self.second)
        second.circuitID = circuit
        // Unasked, as before #841, the circuit's last car is taken…
        let unasked = try ProjectLogbook.enter(second, into: logbook)
        #expect(unasked.entry.car == "GR86")
        try logbook.remove(id: unasked.entry.id)
        // …answered with no car, none is.
        guard
            case .entered(let enrolment) = try ProjectLogbook.file(
                second, as: .newSession(car: ""), thisSession: nil, into: logbook)
        else {
            Issue.record("a new session was not entered")
            return
        }
        #expect(enrolment.entry.car.isEmpty)
    }

    @Test func anotherSessionJoinsTheChosenOne() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = try enterFirst(into: logbook)
        let other = LogbookEntry(
            file: .init(path: "/elsewhere.csv", contentHash: "elsewhere", byteCount: 1, importerID: "x"), car: "Miata")
        try logbook.save(other)

        let filing = try ProjectLogbook.file(
            try request(for: Self.second), as: .session(other.id), thisSession: entry.id, into: logbook)
        guard case .joined(let joined, _) = filing else {
            Issue.record("the file was not kept on the chosen session")
            return
        }
        #expect(joined.id == other.id)
        #expect(logbook.entries().count == 2)
        #expect(logbook.entry(id: other.id)?.furtherFiles.count == 1)
        #expect(logbook.entry(id: entry.id)?.furtherFiles.isEmpty == true, "not this session's")
        // A session that is not there is said so, and nothing is written.
        #expect(throws: ProjectLogbook.FilingError.self) {
            try ProjectLogbook.file(
                try request(for: "coaching-laps.csv"), as: .session(UUID()), thisSession: nil, into: logbook)
        }
        #expect(throws: ProjectLogbook.FilingError.self) {
            try ProjectLogbook.file(
                try request(for: "coaching-laps.csv"), as: .thisSession, thisSession: nil, into: logbook)
        }
        #expect(logbook.entries().count == 2)
    }

    // MARK: - Moving and undoing

    @Test func aMovedLoggerIsFoundAgainAndTheRecordLearnsANewPlace() throws {
        let logbook = temporaryLogbook()
        let folder = FileManager.default.temporaryDirectory.appending(path: "whose-move-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            try? FileManager.default.removeItem(at: folder)
        }
        let entry = try enterFirst(into: logbook)
        let ecu = folder.appending(path: "ecu.csv")
        try FileManager.default.copyItem(at: fixture(Self.second), to: ecu)
        try ProjectLogbook.join(ecu, importerID: nil, to: entry.id, logbook: logbook)
        #expect(ProjectLogbook.relinkedFurtherURL(for: entry.id, at: ecu, logbook: logbook) != nil)
        let lineUp = LoggerLineUp(offset: 17.5, origin: .byHand)
        let hash = try LogbookEntry.hash(of: ecu).hex
        #expect(try logbook.lineUpFurtherFile(contentHash: hash, of: entry.id, as: lineUp))

        // Moved by the project's side: the record's path and bookmark lead nowhere, and it learns.
        let moved = folder.appending(path: "moved")
        try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
        let there = moved.appending(path: "renamed.csv")
        try FileManager.default.copyItem(at: ecu, to: there)
        try FileManager.default.removeItem(at: ecu)
        #expect(ProjectLogbook.relinkFurtherFile(of: entry.id, to: there, logbook: logbook), "found by its bytes")
        #expect(logbook.entry(id: entry.id)?.furtherFiles.first?.path == there.path)
        #expect(logbook.entry(id: entry.id)?.furtherFiles.first?.lineUp == lineUp, "moved, and lined up as it was")
        #expect(!ProjectLogbook.relinkFurtherFile(of: entry.id, to: there, logbook: logbook), "nothing more to learn")
    }
}
