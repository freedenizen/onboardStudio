import AppKit
import Importers
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

// The sessions that list a video under Videos are those its data is from now (#1096).
extension VideoComparisonTests {
    private var saved: URL { directory.appending(path: "Morning.onboardproj") }

    private func videos(of entry: LogbookEntry) -> [String] {
        AppLogbook.shared.entry(id: entry.id)?.projects.map(\.name) ?? []
    }

    /// Once what is open now has been compiled, and the sessions that list it have been looked at.
    private func settled(_ editor: EditorModel) async throws {
        editor.syncFromDocument()
        try await Task.sleep(for: .milliseconds(50))
        try await wait("still compiling") { editor.compileReads == nil }
        try await Task.sleep(for: .milliseconds(400))
    }

    private func save(_ editor: EditorModel) throws {
        _ = try editor.document.snapshot(contentType: .onboardProject)
        try ProjectPackage.write(editor.project).write(to: saved, options: .atomic, originalContentsURL: nil)
    }

    private func open(_ project: Project, at url: URL?) -> EditorModel {
        let editor = EditorModel(document: ProjectDocument(project: project), fileURL: url)
        editor.undoManager = UndoManager()
        return editor
    }

    /// A video of the session, saved where `saved` says.
    private func savedVideo(of entry: LogbookEntry) async throws -> EditorModel {
        let editor = open(Project(), at: saved)
        // Adding is a step of its own, and not one with what the test does next.
        editor.undoManager?.groupsByEvent = false
        group(editor) { editor.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
        try await wait("the file is not read") {
            editor.sessions.count == 1 && !editor.addedDataIsPending && editor.compileReads == nil
        }
        editor.undoManager?.groupsByEvent = true
        try save(editor)
        #expect(videos(of: entry) == ["Morning"])
        return editor
    }

    private func drive() throws -> (LogbookEntry, URL) {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/racechrono-v3.csv")
        let entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racechrono-csv", circuitID: nil)
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        return (entry, url)
    }

    private func relink(_ editor: EditorModel, to url: URL) async throws {
        let input = try #require(editor.project.dataInputs.first)
        editor.relink(input, to: url)
        try await wait("not relinked") { editor.project.dataInputs.first?.source != input.source }
        try await settled(editor)
    }

    /// Relinked to another session's drive, the video is listed there. The first lists it until that is saved: closed
    /// without saving, it is the first one's still.
    @Test func aRelinkedVideoIsOffItsSessionOnceSaved() async throws {
        let made = try session(nil)
        let (other, url) = try drive()
        defer { leaveNothing(made, other) }
        let editor = try await savedVideo(of: made)
        let input = editor.project.dataInputs.first
        try await relink(editor, to: url)
        #expect(videos(of: made) == ["Morning"] && videos(of: other) == ["Morning"])
        // Nothing of the other's was ever saved.
        editor.undoManager?.undo()
        try await settled(editor)
        #expect(editor.project.dataInputs.first == input)
        #expect(videos(of: made) == ["Morning"] && videos(of: other).isEmpty)

        editor.undoManager?.redo()
        try await settled(editor)
        try save(editor)
        editor.scheduleCompile()
        try await settled(editor)
        #expect(videos(of: made).isEmpty && videos(of: other) == ["Morning"])
        // And the Undo of it, which is not saved yet.
        editor.undoManager?.undo()
        try await settled(editor)
        #expect(videos(of: made) == ["Morning"] && videos(of: other) == ["Morning"])
    }

    @Test func closedWithoutSavingAVideoIsItsSessionsAsSaved() async throws {
        let made = try session(nil)
        let (other, url) = try drive()
        defer { leaveNothing(made, other) }
        try await relink(savedVideo(of: made), to: url)
        // As if the app had quit: the next window puts it right.
        let onDisk = try ProjectPackage.read(FileWrapper(url: saved))
        #expect(videos(of: other) == ["Morning"])
        let again = open(onDisk, at: saved)
        again.scheduleCompile()
        try await wait("the file is not read") { again.sessions.count == 1 && again.compileReads == nil }
        try await settled(again)
        #expect(videos(of: made) == ["Morning"] && videos(of: other).isEmpty)
        // And closed, its window does.
        try await relink(again, to: url)
        #expect(videos(of: other) == ["Morning"])
        EditorModel.closed(saved)
        try await wait("still listed") { videos(of: other).isEmpty }
        #expect(videos(of: made) == ["Morning"])
    }

    @Test func aVideoWithItsDataFileRemovedIsOffItsSessionOnceSavedAndClosed() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let editor = try await savedVideo(of: made)
        editor.removeInput(try #require(editor.project.dataInputs.first?.id))
        try await settled(editor)
        #expect(videos(of: made) == ["Morning"], "its file has the session's data still")
        try save(editor)
        EditorModel.closed(saved)
        try await wait("still listed") { videos(of: made).isEmpty }
    }

    /// Its drive unplugged, or its file not to be read: that says nothing of whose it is.
    @Test func aVideoThatCannotBeReadStaysListed() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let editor = try await savedVideo(of: made)
        editor.removeInput(try #require(editor.project.dataInputs.first?.id))
        for unreadable in [false, true] {
            try? FileManager.default.removeItem(at: saved)
            if unreadable { try Data("not a project".utf8).write(to: saved) }
            try await settled(editor)
            EditorModel.closed(saved)
            try await Task.sleep(for: .milliseconds(400))
            #expect(videos(of: made) == ["Morning"])
        }
    }

    /// Never saved, a video is listed nowhere, so closing it leaves nothing behind.
    @Test func aVideoNeverSavedIsOnNoList() async throws {
        let made = try session(nil)
        defer { leaveNothing(made) }
        let editor = try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: made.id) }
        #expect(editor.savedURL == nil && editor.logbookEntryIDs == [made.id] && videos(of: made).isEmpty)
        EditorModel.closed(editor.savedURL)
        #expect(videos(of: made).isEmpty)
    }

    // MARK: - Laps left out beside a relinked file (#1097)

    /// An invented drive round a circle of 200 m as RaceChrono writes it, from `start` seconds into it, with a lap
    /// beginning at each of `laps`.
    private func log(_ name: String, laps: [Double], from start: Double = 0) throws -> URL {
        var lines = [
            "This file is created using RaceChrono Pro v9.1.3 ( http://racechrono.com/ ).", "Format,3",
            "Session title,\"Invented\"", "Session type,Lap timing", "Track name,\"Invented\"", "Driver name,\"\"",
            "Created,01/01/2030,10:00", "Note,\"\(name)\"", "",
            "timestamp,fragment_id,lap_number,elapsed_time,distance_traveled,latitude,longitude,speed",
            "unix time,,,s,m,deg,deg,m/s", ",,,,,100: gps,100: gps,100: gps",
        ]
        for index in Int(start * 5)...1000 {
            let time = Double(index) / 5
            let angle = time * 30 / 200
            let (north, east) = (200 * sin(angle) / 111_195, 200 * (1 - cos(angle)) / (111_195 * 0.7071068))
            lines.append(
                String(
                    format: "%.2f,0,%d,%.2f,%.1f,%.7f,%.7f,30.0", 1_893_578_400 + time,
                    laps.lastIndex { $0 <= time }.map { $0 + 1 } ?? 1, time - start, (time - start) * 30, 45 + north,
                    -122 + east))
        }
        let url = directory.appending(path: "\(name).csv")
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A video from an earlier version has a mapping and laps of its own. Relinked to another export of the drive whose
    /// laps are cut elsewhere, it stays with its session, and Coaching shows that, so the lap left out there is the
    /// session's. Shown on the video's laps, a mark is the moment it was made for and not a lap's number.
    @Test(arguments: [0.0, 50]) func aLapLeftOutBesideAnotherExportIsTheSessions(from start: Double) async throws {
        let own = try log("own", laps: [0, 40, 80, 120, 160])
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: own), file: own, importerID: "racechrono-csv", circuitID: nil)
        entry.date = Date(timeIntervalSince1970: 1_000_000_000)
        entry.lapTiming = .file()
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        defer { leaveNothing(entry) }
        let editor = try await video { $0.addSessionData(at: own, entryID: entry.id) }
        editor.undoManager?.groupsByEvent = true
        let id = try #require(editor.project.dataInputs.first?.id)
        editor.updateInput(id, name: "As Before") {
            $0.changeDataSettings { ($0.logbookMapping, $0.followsLogbookLaps) = (nil, false) }
        }
        try await relink(editor, to: log("again", laps: [0, 30, 60, 100, 140], from: start))
        #expect(editor.project.dataInputs.first?.dataSettings?.logbookEntryID == entry.id)

        let source = CoachingTarget.shared.source(beside: editor)
        try #require(source is LogbookCoachingSource)
        await source.load()
        let lap = try #require(source.session?.laps.first { $0.number == 3 })
        let end = try #require(lap.end)
        #expect(abs(end - lap.start - 40) < 0.5, "the session's lap 3")
        await source.markLap(lap, as: .traffic, undo: nil)
        let marks = try #require(AppLogbook.shared.entry(id: entry.id)?.lapMarks)
        #expect(marks.count == 1 && abs(marks[0].time - (lap.start + end) / 2) < 0.5)
        // Halfway through its lap 3, at 100 s, the video's lap 4 begins.
        let input = try #require(editor.project.dataInputs.first)
        let shown = ReplayModel.lapMarks(of: input, in: editor.project)
        #expect(shown == marks)
        #expect(editor.sessions[id]?.laps.filter { shown.mark(of: $0) != nil }.map(\.number) == [4])
    }
}
