import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// The Logbook's Undo takes back what an edit changed, and nothing that something else wrote on the same session or day
/// between the edit and its Undo.
@Suite("Undo in the Logbook and what came since (#1076)")
struct LogbookUndoSinceTests {
    /// What the app writes on a session with no step of the Logbook window's Undo.
    enum Since: String, CaseIterable, CustomTestStringConvertible {
        case nothing = "nothing, as nothing was written"
        case traffic = "a corner marked as traffic in Coaching"
        case coached = "the lap and the comparison chosen in Coaching"
        case lapLeftOut = "a lap left out in Coaching"
        case weather = "the weather looked up"
        case project = "the video made from it"
        case export = "the video exported from it"
        case fileMoved = "where its data file is now"
        case loggerMoved = "where its other logger's file is now"
        case runs = "the start and finish set for it in a video"

        var testDescription: String { rawValue }

        // Written twice, on the session and on what it should come to: the same ones.
        private static let span = TrafficSpan(start: 1, end: 2)
        private static let mark = LapMark(time: 30, reason: .traffic)

        func write(on entry: inout LogbookEntry) {
            let id = InputID(entry.id)
            switch self {
            case .nothing: break
            case .traffic:
                entry.coaching = CoachingSettings(dataInputID: id, traffic: [Self.span])
            case .coached:
                entry.coaching = CoachingSettings(dataInputID: id, lap: 2, reference: .fastestRolling)
            case .lapLeftOut:
                entry.lapMarks = [Self.mark]
                entry.laps[0].notCounted = .traffic
                (entry.bestLap, entry.bestLapNumber) = (62, 2)
            case .weather:
                (entry.conditions.weather, entry.conditions.ambientCelsius) = (.rain, 12)
                entry.weatherLookedUp = Date(timeIntervalSince1970: 1)
            case .project: entry.projects.append(.init(path: "/v/a.onboardproj", name: "a"))
            case .export: entry.exports.append(.init(path: "/v/a.mp4", name: "a.mp4"))
            case .fileMoved: entry.file.path = "/moved/a.csv"
            case .loggerMoved: entry.furtherFiles[0].path = "/moved/ecu.csv"
            case .runs:
                entry.runLines = RunLines(
                    start: LapLineSpec(latitude: 1, longitude: 1), finish: LapLineSpec(latitude: 1.1, longitude: 1))
            }
        }
    }

    /// The edits whose Undo is asked for: of the session's own fields, and of its conditions.
    enum Edit: String, CaseIterable, CustomTestStringConvertible {
        case car = "its car changed"
        case tyres = "its tyres noted"

        var testDescription: String { rawValue }

        func make(on entry: inout LogbookEntry) {
            switch self {
            case .car: entry.car = "Blue"
            case .tyres: entry.conditions.tyres = "Slicks"
            }
        }
    }

    static func logbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "since-\(UUID().uuidString)"))
    }

    @Test(arguments: Edit.allCases, Since.allCases)
    func anEditTakenBackLeavesWhatWasWrittenOnTheSessionSince(edit: Edit, since: Since) throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var entry = LogbookEntry(
            file: .init(path: "/d/a.csv", contentHash: "a", byteCount: 1, importerID: "x"), car: "Red",
            laps: [.init(number: 1, seconds: 60, isComplete: true), .init(number: 2, seconds: 62, isComplete: true)],
            bestLap: 60, bestLapNumber: 1)
        entry.furtherFiles = [.init(path: "/d/ecu.csv", contentHash: "e", byteCount: 1, importerID: "x")]
        try logbook.save(entry)
        // As it is kept, whose dates are not to the last digit.
        entry = try #require(logbook.entry(id: entry.id))

        let before = logbook.snapshot()
        var edited = entry
        edit.make(on: &edited)
        try logbook.save(edited)
        let change = LogbookChange(from: before, to: logbook.snapshot())

        var written = try #require(logbook.entry(id: entry.id))
        since.write(on: &written)
        try logbook.save(written)

        // Neither Undo nor Redo takes it: the session is as it was but for that.
        for (step, isUndone) in [(change.reversed, true), (change, false)] {
            try logbook.apply(step)
            var expected = entry
            if !isUndone { edit.make(on: &expected) }
            since.write(on: &expected)
            let found = try #require(logbook.entry(id: entry.id))
            expected.modified = found.modified
            #expect(found == expected, "\(isUndone ? "Undo" : "Redo") of \(edit.rawValue) took back \(since.rawValue)")
        }
    }
}
