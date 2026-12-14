import Foundation
import Importers
import ProjectModel
import Testing

@testable import MediaKit

/// #869: what the status line says once a data file added to a project is filed in the Logbook.
/// *Already in the logbook* is for a file the user added by hand; a project made from a session
/// adds that session's own file, and saying so of it reads as a mistake.
@Suite("What is said of a filed data file (#869)", .serialized)
struct FilingStatusLineTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    func request(_ name: String) throws -> ProjectLogbook.Request {
        let url = Self.fixtures.appending(path: name)
        return ProjectLogbook.Request(url: url, session: try FormatDetector.importSession(at: url), car: "GR86")
    }

    func withLogbook(_ body: (Logbook) throws -> Void) rethrows {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "filing-line-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try body(logbook)
    }

    static func title(_ entry: LogbookEntry) -> String { "the session \(entry.id)" }

    @Test func aFileTheLogbookAlreadyHasIsNewsOnlyWhenAddedByHand() throws {
        try withLogbook { logbook in
            let first = try ProjectLogbook.file(request("racechrono-v3.csv"), as: nil, thisSession: nil, into: logbook)
            let again = try ProjectLogbook.file(request("racechrono-v3.csv"), as: nil, thisSession: nil, into: logbook)
            guard case .entered(let known) = again else {
                Issue.record("the file was not found as the session it is")
                return
            }
            #expect(!known.isNew)
            // By hand: the user may not know the Logbook has it.
            #expect(
                again.statusLine(of: "racechrono-v3.csv", fromLogbook: false, title: Self.title)
                    == "racechrono-v3.csv is already in the logbook: \(Self.title(known.entry)).")
            // From the Logbook — New Project on the session: nothing to tell.
            #expect(again.statusLine(of: "racechrono-v3.csv", fromLogbook: true, title: Self.title) == nil)
            // Entered for the first time is news either way.
            guard case .entered(let entered) = first else {
                Issue.record("the first filing did not enter the file")
                return
            }
            #expect(entered.isNew)
            for fromLogbook in [false, true] {
                #expect(
                    first.statusLine(of: "racechrono-v3.csv", fromLogbook: fromLogbook, title: Self.title)
                        == "Entered \(entered.entry.title) in the logbook.")
            }
        }
    }

    @Test func aFurtherLoggerAlreadyKeptIsNewsOnlyWhenAddedByHand() throws {
        try withLogbook { logbook in
            let first = try ProjectLogbook.file(request("racechrono-v3.csv"), as: nil, thisSession: nil, into: logbook)
            guard case .entered(let session) = first else {
                Issue.record("the first file was not entered")
                return
            }
            let kept = try ProjectLogbook.file(
                request("racechrono-v3-noisy.csv"), as: .thisSession, thisSession: session.entry.id, into: logbook)
            let again = try ProjectLogbook.file(
                request("racechrono-v3-noisy.csv"), as: nil, thisSession: nil, into: logbook)
            guard case .joined(_, let isNew) = again else {
                Issue.record("the kept file was not found as another logger")
                return
            }
            #expect(!isNew)
            #expect(
                again.statusLine(of: "racechrono-v3-noisy.csv", fromLogbook: false, title: Self.title)
                    == "racechrono-v3-noisy.csv is already in the logbook, as another logger of "
                    + "\(Self.title(session.entry)).")
            #expect(again.statusLine(of: "racechrono-v3-noisy.csv", fromLogbook: true, title: Self.title) == nil)
            // Kept for the first time is news either way.
            #expect(
                kept.statusLine(of: "racechrono-v3-noisy.csv", fromLogbook: true, title: Self.title)?
                    .hasPrefix("Kept racechrono-v3-noisy.csv with ") == true)
        }
    }

    /// A session's file added from the Logbook is asked about as any file is (#853): with no
    /// question while the Logbook knows it, and asked once it does not — removed since, or changed
    /// past knowing — so the drive is not counted twice.
    @Test func aSessionsFileIsAskedAboutOnlyWhenTheLogbookNoLongerKnowsIt() throws {
        try withLogbook { logbook in
            let url = Self.fixtures.appending(path: "racechrono-v3.csv")
            let filing = try ProjectLogbook.file(request("racechrono-v3.csv"), as: nil, thisSession: nil, into: logbook)
            guard case .entered(let enrolment) = filing else {
                Issue.record("the file was not entered")
                return
            }
            let known = try ProjectLogbook.read(url, logbook: logbook)
            #expect(known.known?.id == enrolment.entry.id)
            #expect(!ProjectLogbook.asks(about: known, projectHasData: true))

            try logbook.remove(id: enrolment.entry.id)
            let unknown = try ProjectLogbook.read(url, logbook: logbook)
            #expect(unknown.known == nil)
            #expect(ProjectLogbook.asks(about: unknown, projectHasData: true))
        }
    }
}
