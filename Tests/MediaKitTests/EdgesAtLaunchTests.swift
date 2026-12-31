import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #992: edges that could not be measured are not measured again at every launch for want of laps that one session has
/// lost, and are once those can be had: its circuit's line put back or another, its file where it was.
@Suite("Edges a launch does not measure again (#992)")
struct EdgesAtLaunchTests {
    /// A Logbook at one circuit through several launches of the app, with a photo that is not clear enough. Counts the
    /// files read, a second or so of work each.
    final class App {
        let store = AerialPhotoStore(
            directory: FileManager.default.temporaryDirectory.appending(path: "edges-\(UUID().uuidString)"))
        var entries: [LogbookEntry]
        /// The sessions whose file has no laps now, and those whose file cannot be read.
        var untimed: Set<UUID> = []
        var unread: Set<UUID> = []
        /// Those whose file is there all the same.
        var unreadable: Set<UUID> = []
        var lines: [UUID: LapLines] = [:]
        var files: [UUID: URL] = [:]
        private(set) var filesRead = 0

        init(sessions: Int) {
            entries = (0..<sessions).map { index in
                var entry = EdgeMeasurementPlanTests.entry(
                    EdgeMeasurementPlanTests.sonoma, added: Double(index), best: 100 + Double(index))
                entry.laps = [LogbookEntry.LapRecord(number: 1, seconds: 100 + Double(index), isComplete: true)]
                return entry
            }
        }

        deinit { try? FileManager.default.removeItem(at: store.directory) }

        func due() throws -> [EdgeMeasurementPlan.Due] {
            EdgeMeasurementPlan.due(
                in: entries, photos: try EdgeMeasurementPlanTests.photo(), notes: try #require(store.edgeNotes()),
                source: source(of:)
            ) { _ in false }
        }

        func source(of entry: LogbookEntry) -> EdgeNote.LapsSource? {
            if unread.contains(entry.id), !unreadable.contains(entry.id) { return nil }
            return .init(
                lines: lines[entry.id] ?? LapLines(), file: files[entry.id].flatMap(EdgeNote.FileMark.init(of:)))
        }

        /// What `LogbookModel.measureNewEdges` does at a launch. Returns how many files that read.
        func launch() throws -> Int {
            filesRead = 0
            for due in try due() {
                let tried = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, source(of: $0) ?? .init()) })
                let reading = EdgeMeasurement.Laps.read(due.sessions) { entry in
                    filesRead += 1
                    if unread.contains(entry.id) { return nil }
                    let timed = PaintedCircuit().session()
                    guard untimed.contains(entry.id) else { return timed }
                    return TelemetrySession(info: timed.info, channels: Array(timed.channels.values), laps: [])
                }
                let note = due.note(of: .unclear, from: reading, tried: tried, source: source(of:))
                guard let note else { continue }
                try store.setEdgeNote(note, for: due.key)
            }
            return filesRead
        }
    }

    /// A session's file has no laps of its own and the circuit's line has gone.
    @Test func aSessionThatCanNoLongerBeTimedDoesNotHaveTheRestReadAtEveryLaunch() throws {
        let app = App(sessions: 4)
        app.untimed = [app.entries[2].id]
        #expect(try app.launch() == 4)
        #expect(try app.launch() == 0)
        #expect(try app.launch() == 0)
        // The line put back.
        app.untimed = []
        app.lines[app.entries[2].id] = LapLines(own: Self.line)
        #expect(try app.launch() == 4)
        #expect(try app.launch() == 0)
        #expect(try #require(app.store.edgeNotes()?.values.first).missing.isEmpty)
    }

    /// Another line that does not time it either is tried once.
    @Test func eachLineIsTriedOnce() throws {
        let app = App(sessions: 3)
        app.untimed = [app.entries[1].id, app.entries[2].id]
        #expect(try app.launch() == 3)
        app.lines[app.entries[1].id] = LapLines(own: Self.line)
        #expect(try app.launch() == 3)
        #expect(try app.launch() == 0)
        app.lines[app.entries[1].id] = LapLines(circuit: Self.line)
        #expect(try app.launch() == 3)
        #expect(try app.launch() == 0)
        // Its file away meanwhile brings nothing.
        app.unread = [app.entries[1].id]
        #expect(try app.launch() == 0)
    }

    /// The same for one whose file is not there.
    @Test func norDoesASessionWhoseFileIsNotThere() throws {
        let app = App(sessions: 4)
        app.unread = [app.entries[2].id]
        #expect(try app.launch() == 4)
        #expect(try app.launch() == 0)
        // Its drive plugged in.
        app.unread = []
        #expect(try app.launch() == 4)
        #expect(try app.launch() == 0)
    }

    /// Nothing says when a file that is there and cannot be read can be, as one that is not down from iCloud.
    @Test func aFileThatIsThereAndCannotBeReadIsTriedAgain() throws {
        let app = App(sessions: 4)
        (app.unread, app.unreadable) = ([app.entries[2].id], [app.entries[2].id])
        #expect(try app.launch() == 4)
        #expect(try app.launch() == 4)
        app.unread = []
        #expect(try app.launch() == 4)
        #expect(try app.launch() == 0)
    }

    /// Without the file of the one measured along nothing is measured, and none of the others is read.
    @Test func withoutTheBestLapsFileNoOtherIsRead() throws {
        let app = App(sessions: 4)
        app.unread = [app.entries[0].id]
        #expect(try app.launch() == 1)
        #expect(try app.launch() == 1)
        app.unread = []
        #expect(try app.launch() == 4)
    }

    /// One removed from the Logbook, or that has no say any more, is waited for no longer.
    @Test func aSessionThatIsGoneIsNotWaitedFor() throws {
        let app = App(sessions: 4)
        app.unread = [app.entries[2].id]
        #expect(try app.launch() == 4)
        app.unread = []
        app.entries.remove(at: 2)
        #expect(try app.launch() == 0)
    }

    /// A file that was cut short, a copy not finished, has no laps; the whole one at the same place has. Nothing else
    /// says so: the session, the photo, the mapping and the lines are as they were.
    @Test func anotherFileAtTheSamePlaceIsTried() throws {
        let app = App(sessions: 2)
        let id = app.entries[1].id
        let file = FileManager.default.temporaryDirectory.appending(path: "cut-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: file) }
        app.files[id] = file
        try Data("short".utf8).write(to: file)
        app.untimed = [id]
        #expect(try app.launch() == 2)
        #expect(try app.launch() == 0)
        app.untimed = []
        try Data("the whole of it".utf8).write(to: file)
        #expect(try app.launch() == 2)
        #expect(try app.launch() == 0)
    }

    /// By its size or by when it was written, and through a link; one that is not there has none.
    @Test func whatTellsAFileFromAnother() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "mark-\(UUID().uuidString).csv")
        let link = file.appendingPathExtension("link")
        defer { for url in [file, link] { try? FileManager.default.removeItem(at: url) } }
        #expect(EdgeNote.FileMark(of: file) == nil)
        func write(_ text: String, at seconds: Double) throws -> EdgeNote.FileMark {
            try Data(text.utf8).write(to: file)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: file.path)
            return try #require(EdgeNote.FileMark(of: file))
        }
        let first = try write("one", at: 1000)
        #expect(first.bytes == 3 && first.modified == 1_000_000)
        #expect(try write("one", at: 1000) == first)
        #expect(try write("two", at: 2000) != first && write("four", at: 1000) != first)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(EdgeNote.FileMark(of: link) == EdgeNote.FileMark(of: file))
    }

    /// A file being copied is another each time it is looked at: `withoutFile` leaves that out.
    @Test func whetherItIsAsTriedCanLeaveTheFileOut() throws {
        let app = App(sessions: 2)
        let sessions = try #require(EdgeMeasurementPlan.sessions(at: EdgeMeasurementPlanTests.sonoma, in: app.entries))
        let mark = try #require(EdgeNote.FileMark(of: URL(fileURLWithPath: #filePath)))
        let source = EdgeNote.LapsSource(mappingKey: "a", file: mark)
        let missing = [EdgeNote.Missing(session: app.entries[1].id, tried: source.withoutFile)]
        #expect(!missing.areAsTried(in: sessions) { _ in source })
        #expect(missing.areAsTried(in: sessions) { _ in source.withoutFile })
        #expect(!missing.areAsTried(in: sessions) { _ in EdgeNote.LapsSource(mappingKey: "b") })
    }

    // MARK: - The notes kept

    static let line = LapLineSpec(latitude: 38.161_400_123_456_7, longitude: -122.454_700_765_432_1)

    /// An earlier build's note says nothing of missing sessions, and holds as it did.
    @Test func aNoteOfAnEarlierBuildHolds() throws {
        let app = App(sessions: 2)
        let newest = app.entries[1].id
        let old =
            #"{"isRemoved": false, "picture": "a.jpg", "refusal": "unclear", "session": "\#(newest.uuidString)"}"#
        try FileManager.default.createDirectory(at: app.store.directory, withIntermediateDirectories: true)
        try Data(#"{"\#(EdgeMeasurementPlanTests.sonoma)": \#(old)}"#.utf8)
            .write(to: app.store.directory.appending(path: "edge-notes.json"))
        let note = try #require(app.store.edgeNotes()?[EdgeMeasurementPlanTests.sonoma])
        #expect(note == EdgeNote(session: newest, picture: "a.jpg", refusal: .unclear) && note.missing.isEmpty)
        #expect(try app.launch() == 0)
    }

    @Test func whatItWaitsForIsKeptWhole() throws {
        let store = App(sessions: 0).store
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let note = EdgeNote(
            session: UUID(), picture: "a.jpg", refusal: .unclear,
            missing: [
                .init(session: UUID(), tried: nil),
                .init(
                    session: UUID(),
                    tried: .init(
                        mappingKey: "speed", lines: LapLines(own: Self.line, circuit: Self.line),
                        file: EdgeNote.FileMark(of: URL(fileURLWithPath: #filePath)))),
            ])
        try store.setEdgeNote(note, for: "here")
        #expect(store.edgeNotes() == ["here": note])
    }

    /// Tried once more, as nobody knows what it waits for; but edges somebody took away stay away.
    @Test func aNoteWhoseMissingSessionsCannotBeReadDoesNotHoldForEver() throws {
        func note(isRemoved: Bool) throws -> EdgeNote {
            let json = #"{"session": "\#(UUID().uuidString)", "isRemoved": \#(isRemoved), "missing": "all of them"}"#
            return try JSONDecoder().decode(EdgeNote.self, from: Data(json.utf8))
        }
        #expect(try note(isRemoved: false).session == nil)
        #expect(try note(isRemoved: true).isRemoved)
    }
}
