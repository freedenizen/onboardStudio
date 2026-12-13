import Foundation
import Importers
import ProjectModel
import Testing

@testable import MediaKit

/// #841, from the review of #853: a file the Logbook keeps as another logger is found again as
/// that, never as the session's laps file; one rule says which session *This Session* is; and it is
/// offered only when there will be a session to join.
@Suite("Whose a data file is: found again (#841)", .serialized)
struct WhoseFileFoundAgainTests {
    let base = WhoseFileTests()
    static let first = WhoseFileTests.first
    static let second = WhoseFileTests.second

    func fixture(_ name: String) -> URL { base.fixture(name) }
    func temporaryLogbook() -> Logbook { base.temporaryLogbook() }
    func enterFirst(into logbook: Logbook) throws -> LogbookEntry { try base.enterFirst(into: logbook) }
    func request(for name: String) throws -> ProjectLogbook.Request { try base.request(for: name) }

    /// A file kept with a session as another logger, added again — to another project, to this one,
    /// through Add to Current Project, or as a project's first data file (no answer) — is found as
    /// that session's other logger, never as its laps file, whatever the answer.
    @Test(arguments: [nil, ProjectLogbook.Owner.newSession(car: "Miata"), .thisSession])
    func aKeptLoggerAddedAgainIsJoinedNotEntered(_ owner: ProjectLogbook.Owner?) throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = try enterFirst(into: logbook)
        _ = try ProjectLogbook.file(
            try request(for: Self.second), as: .thisSession, thisSession: entry.id, into: logbook)
        let before = try #require(logbook.entry(id: entry.id))

        let again = try ProjectLogbook.file(try request(for: Self.second), as: owner, thisSession: nil, into: logbook)
        guard case .joined(let session, let isNew) = again else {
            Issue.record("the kept logger was filed as a session's own file: \(again)")
            return
        }
        #expect(session.id == entry.id && !isNew)
        #expect(logbook.entries().count == 1)
        #expect(logbook.entry(id: entry.id) == before, "nothing written")
    }

    /// The session's own file, added again, is found as the session, as before.
    @Test func theSessionsOwnFileAddedAgainIsTheSession() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = try enterFirst(into: logbook)
        let again = try ProjectLogbook.file(
            try request(for: Self.first), as: .thisSession, thisSession: nil, into: logbook)
        guard case .entered(let enrolment) = again else {
            Issue.record("the session's own file was kept as another logger")
            return
        }
        #expect(enrolment.entry.id == entry.id && !enrolment.isNew)
    }

    /// One rule says which session *This Session* is, for the sheet and for the filing: the entry
    /// the first data file remembers while the Logbook still has it, else the one it was kept with,
    /// else the one its bytes are in.
    @Test func thisSessionIsTheFirstFilesSessionAsTheLogbookHasItNow() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let entry = try enterFirst(into: logbook)
        let url = fixture(Self.first)
        #expect(
            ProjectLogbook.sessionOfFirstFile(entryID: entry.id, joinedTo: nil, at: url, logbook: logbook)?.id
                == entry.id)
        // A stale id — the session removed and the file entered again — is found again by the bytes.
        try logbook.remove(id: entry.id)
        let anew = try enterFirst(into: logbook)
        #expect(
            ProjectLogbook.sessionOfFirstFile(entryID: entry.id, joinedTo: nil, at: url, logbook: logbook)?.id
                == anew.id)
        // A first file kept with a session as its logger: that session.
        let ecu = fixture(Self.second)
        _ = try ProjectLogbook.file(
            try request(for: Self.second), as: .thisSession, thisSession: anew.id, into: logbook)
        #expect(
            ProjectLogbook.sessionOfFirstFile(entryID: nil, joinedTo: anew.id, at: ecu, logbook: logbook)?.id == anew.id
        )
        // Nothing in the Logbook: none, and *This Session* is not offered.
        try logbook.remove(id: anew.id)
        #expect(ProjectLogbook.sessionOfFirstFile(entryID: anew.id, joinedTo: nil, at: url, logbook: logbook) == nil)
    }

    /// Several files at once on a project with no data: *This Session* is the first file's, offered
    /// only when the first will be a session the others can join — not when it cannot be read.
    @Test func thisSessionIsOfferedOnlyWhenTheFirstOfSeveralCanBeJoined() throws {
        let logbook = temporaryLogbook()
        let bad = FileManager.default.temporaryDirectory.appending(path: "whose-bad-\(UUID().uuidString).csv")
        try "not,telemetry\n1,2\n".write(to: bad, atomically: true, encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            try? FileManager.default.removeItem(at: bad)
        }
        let readable = try ProjectLogbook.read(fixture(Self.first), logbook: logbook)
        let unreadable = try ProjectLogbook.read(bad, logbook: logbook)
        #expect(ProjectLogbook.willBeASession(readable))
        #expect(!ProjectLogbook.willBeASession(unreadable))
        // A first file the Logbook knows already is that session.
        let entry = try enterFirst(into: logbook)
        let known = try ProjectLogbook.read(fixture(Self.first), logbook: logbook)
        #expect(ProjectLogbook.willBeASession(known) && known.known?.id == entry.id)
    }

    /// The pair `DataAlignmentUITests` adds through Testing ▸ More Fixtures (#842): the ECU log,
    /// added to a project that has the GPS logger's file, is asked about, *This Session* is offered
    /// for it, and the answer keeps it with the logger's session.
    @Test func theLineUpPairsECULogIsAskedAboutAndKeptWithTheLoggersSession() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let logger = fixture(".line-up/line-up-logger.csv")
        let ecu = fixture(".line-up/line-up-ecu.csv")
        #expect(ProjectLogbook.willBeASession(try ProjectLogbook.read(logger, logbook: logbook)))
        #expect(ProjectLogbook.asks(about: try ProjectLogbook.read(ecu, logbook: logbook), projectHasData: true))

        let request = { (url: URL) in
            ProjectLogbook.Request(url: url, session: try FormatDetector.importSession(at: url), car: "")
        }
        guard
            case .entered(let enrolment) = try ProjectLogbook.file(
                request(logger), as: nil, thisSession: nil, into: logbook)
        else {
            Issue.record("the logger's file was not entered as a session")
            return
        }
        let joined = try ProjectLogbook.file(
            request(ecu), as: .thisSession, thisSession: enrolment.entry.id, into: logbook)
        guard case .joined(let session, let isNew) = joined else {
            Issue.record("the ECU log was not kept with the logger's session: \(joined)")
            return
        }
        #expect(session.id == enrolment.entry.id && isNew)
        #expect(logbook.entries().count == 1)
    }
}
