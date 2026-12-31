import AppKit
import Importers
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// What a video compares its laps with (#937): its own, begun with the session's and set where it is drawn.
@MainActor
@Suite("A video has its own comparison (#937)", .serialized)
struct VideoComparisonTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "comparison-\(UUID().uuidString)")

    init() throws {
        try AppTestSupport.requireOwnFolders()
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// When its sessions were driven, which no other suite's were. With no date and no circuit a session goes on the
    /// day that has the most sessions today, another suite's, whose clean-up then finds it there.
    private static let day = Date(timeIntervalSince1970: 1_000_000_000)

    func leaveNothing(_ entries: LogbookEntry...) {
        entries.forEach { try? AppLogbook.shared.remove(id: $0.id) }
        Set(entries.compactMap(\.trackDayID)).forEach { try? AppLogbook.shared.removeDay(id: $0) }
        try? FileManager.default.removeItem(at: directory)
        LogbookModel.shared.reload()
    }

    /// The fixture's laps in a file of the test's own, so that each is a session of its own.
    private func laps(_ name: String = "laps") throws -> URL {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/coaching-laps.csv")
        let url = directory.appending(path: "\(name).csv")
        try (Data(contentsOf: fixture) + Data("# \(url.path)\n".utf8)).write(to: url)
        return url
    }

    /// `timing`: what the Logbook notes that timed its laps; `nil` as an earlier build left it.
    func session(_ settings: CoachingSettings?, timing: SessionTiming? = .file()) throws -> LogbookEntry {
        let url = try laps()
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv", circuitID: nil,
            car: "Red")
        entry.date = Self.day
        entry.coaching = settings
        entry.lapTiming = timing
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        return try #require(LogbookModel.shared.entry(id: entry.id))
    }

    func wait(_ what: Comment, until isDone: () -> Bool) async throws {
        for _ in 0..<400 where !isDone() { try await Task.sleep(for: .milliseconds(25)) }
        try #require(isDone(), what)
    }

    /// A new video to which `add` adds data, once all of it has been read.
    func video(_ add: (EditorModel) -> Void) async throws -> EditorModel {
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        let undo = UndoManager()
        undo.groupsByEvent = false
        editor.undoManager = undo
        group(editor) { add(editor) }
        try await wait("the files are not read") {
            !editor.sessions.isEmpty && editor.sessions.count == editor.project.dataInputs.count
                && !editor.addedDataIsPending && editor.compileReads == nil
        }
        return editor
    }

    func group(_ editor: EditorModel, _ body: () -> Void) {
        editor.undoManager?.beginUndoGrouping()
        body()
        editor.undoManager?.endUndoGrouping()
    }

    /// The session's choices as Coaching keeps them, under an id that is no file's of a video.
    static func kept(
        _ reference: CoachingSettings.Reference = .fastestRolling, lap: Int? = 2
    ) -> CoachingSettings {
        CoachingSettings(
            dataInputID: InputID(UUID()), lap: lap, reference: reference, alignByPosition: true,
            lapMarks: [LapMark(time: 1, reason: .traffic)])
    }

    // MARK: - What it begins with

    @Test func aNewVideoBeginsWithTheSessionsChoicesAndKeepsItsOwn() async throws {
        var entry = try session(Self.kept())
        defer { leaveNothing(entry) }
        let editor = try await video { editor in
            PendingLogbookOpen.shared.request = LogbookOpenRequest(entry: entry)
            EditorView.openFromLogbook(into: editor, openWindow: EnvironmentValues().openWindow)
        }
        let input = try #require(editor.project.dataInputs.first)
        let begun = CoachingSettings(
            dataInputID: input.id, lap: 2, reference: .fastestRolling, alignByPosition: true)
        #expect(editor.project.coaching == begun, "the lap and the comparison, and no copy of the marks")

        // Another lap tried in Coaching on the session changes no video.
        entry.coaching?.reference = .lap(3)
        entry.coaching?.lap = 1
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        editor.logbookChanged()
        try await wait("still compiling") { editor.compileReads == nil }
        #expect(editor.project.coaching == begun)

        // It came with the file, and goes with it.
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(editor.project.dataInputs.isEmpty && editor.project.coaching == nil)
    }

    /// The file dropped on an empty video is the session's too, and is found to be once it has been read.
    @Test func aDroppedFileOfASessionBeginsWithItsChoices() async throws {
        let entry = try session(Self.kept(.lap(3)))
        defer { leaveNothing(entry) }
        let editor = try await video { $0.addDataInput(at: directory.appending(path: "laps.csv")) }
        let input = try #require(editor.project.dataInputs.first)
        #expect(input.dataSettings?.logbookEntryID == entry.id)
        #expect(
            editor.project.coaching
                == CoachingSettings(dataInputID: input.id, lap: 2, reference: .lap(3), alignByPosition: true))
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(editor.project.dataInputs.isEmpty && editor.project.coaching == nil)
    }

    /// The same of New Video: with nothing known to time the session, the video may find other laps for itself, and
    /// begins with the best one.
    @Test func aNewVideoTakesNoLapsByNumbersThatMayBeOthers() async throws {
        let entry = try session(Self.kept(.lap(3)), timing: nil)
        defer { leaveNothing(entry) }
        let editor = try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
        #expect(editor.project.dataInputs.first?.dataSettings?.logbookEntryID == entry.id)
        #expect(editor.project.coaching == nil)
    }

    /// While the Logbook does not know what timed the laps, their numbers may stand for others in the file dropped.
    @Test func aDroppedFileTakesNoLapsByNumbersThatMayBeOthers() async throws {
        let entry = try session(Self.kept(.lap(3)), timing: nil)
        defer { leaveNothing(entry) }
        let editor = try await video { $0.addDataInput(at: directory.appending(path: "laps.csv")) }
        #expect(editor.project.dataInputs.first?.dataSettings?.logbookEntryID == entry.id)
        #expect(editor.project.coaching == nil)
    }

    @Test func aSessionWithNoChoicesGivesNone() async throws {
        let entry = try session(nil)
        defer { leaveNothing(entry) }
        let editor = try await video { $0.addSessionData(at: directory.appending(path: "laps.csv"), entryID: entry.id) }
        #expect(editor.project.coaching == nil)
    }

    // MARK: - Set in the video

    @Test func aChangeIsOneStepAndKeepsTheMarks() async throws {
        defer { leaveNothing() }
        let url = try laps()
        let editor = try await video { $0.addDataInput(at: url) }
        defer { LogbookModel.shared.entries.filter { $0.file.path == url.path }.forEach { leaveNothing($0) } }
        let id = try #require(editor.project.dataInputs.first?.id)
        #expect(editor.comparison(of: id) == CoachingSettings(dataInputID: id) && editor.project.coaching == nil)
        let marks = [LapMark(time: 1, reason: .traffic)]
        group(editor) {
            editor.edit("Mark") { $0.coaching = CoachingSettings(dataInputID: id, lap: 2, lapMarks: marks) }
        }
        group(editor) { editor.changeComparison(of: id, name: "Change Comparison") { $0.reference = .fastestRolling } }
        #expect(
            editor.project.coaching
                == CoachingSettings(dataInputID: id, lap: 2, reference: .fastestRolling, lapMarks: marks))
        #expect(editor.undoManager?.undoMenuItemTitle == "Undo Change Comparison")
        editor.undoManager?.undo()
        editor.syncFromDocument()
        #expect(editor.project.coaching == CoachingSettings(dataInputID: id, lap: 2, lapMarks: marks))
        // The same again is no step.
        let title = editor.undoManager?.undoMenuItemTitle
        group(editor) { editor.changeComparison(of: id, name: "Change Comparison") { $0.lap = 2 } }
        #expect(editor.project.coaching?.lap == 2 && title == "Undo Mark")
    }

    /// The exports of one lap are of the lap chosen, once the video has been read with it.
    @Test func theExportsFollowTheChoice() async throws {
        defer { leaveNothing() }
        let url = try laps()
        let editor = try await video { $0.addDataInput(at: url) }
        defer { LogbookModel.shared.entries.filter { $0.file.path == url.path }.forEach { leaveNothing($0) } }
        let id = try #require(editor.project.dataInputs.first?.id)
        #expect(editor.fileOfCoachingExports == id && editor.comparisonIsRead)
        let session = try #require(editor.sessions[id])
        let laps = CoachingContent.completeLaps(of: session)
        let automatic = try #require(editor.lapOfCoachingExports(of: id, among: laps))
        let loaded = try #require(editor.loadedForExport)
        #expect(ProjectCompiler.coachingLap(in: loaded)?.lap.number == automatic.number)
        group(editor) {
            editor.changeComparison(of: id, name: "Change Lap to Export") {
                $0.lap = 2
                $0.reference = .lap(3)
            }
        }
        #expect(!editor.comparisonIsRead, "what is loaded is of the choice before")
        try await wait("not read again") { editor.comparisonIsRead }
        let again = try #require(editor.loadedForExport)
        let read = try #require(ProjectCompiler.coachingLap(in: again))
        #expect(read.lap.number == 2 && read.track.referencePhrase.contains("3"))
    }

    /// The corners listed are of the lap chosen last, each time one is, and what is not in the video is said to be so.
    @Test func theCornersListedAreOfTheLapChosenLast() async throws {
        defer { leaveNothing() }
        let url = try laps()
        let editor = try await video { $0.addDataInput(at: url) }
        defer { LogbookModel.shared.entries.filter { $0.file.path == url.path }.forEach { leaveNothing($0) } }
        let id = try #require(editor.project.dataInputs.first?.id)
        let clip = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/test-3s.mp4")
        group(editor) {
            editor.edit("Add Clip") {
                $0.inputs.append(
                    Input(label: "clip", source: MediaReference(path: clip.path), kind: .video(VideoInputSettings())))
                $0.settings.duration = 170
            }
        }
        try await wait("the laps are not all in the video") { editor.duration > 160 }
        let lost = ExportRange.eachCorner(onlyOpportunities: true)
        func choose(_ lap: Int) async throws -> CornerExportList {
            group(editor) { editor.changeComparison(of: id, name: "Change Lap to Export") { $0.lap = lap } }
            #expect(await ExportSheet.corners(lost, of: editor) == nil, "read before the video was")
            try await wait("not read again") { editor.comparisonIsRead }
            return try #require(await ExportSheet.corners(lost, of: editor))
        }
        #expect(try await choose(4) == CornerExportList())
        #expect(try await choose(2).files.contains { $0.title == "Turn 1" })
        #expect(try await choose(4) == CornerExportList())
        #expect(try await choose(2).files.contains { $0.title == "Turn 1" })
    }

    /// A video has one comparison: another file's is only changed over to, never silently.
    @Test func anotherFilesLapsAreChangedOverTo() async throws {
        defer { leaveNothing() }
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        let files = ["a", "b"].map {
            Input(label: $0, source: MediaReference(path: "/nowhere/\($0).csv"), kind: .data(DataInputSettings()))
        }
        editor.edit("Add Data") {
            $0.inputs = files
            $0.coaching = CoachingSettings(dataInputID: files[0].id, lap: 2, reference: .lap(3))
        }
        #expect(editor.comparison(of: files[0].id)?.lap == 2 && editor.comparison(of: files[1].id) == nil)
        let words = editor.changeOverWords(of: files[1].id)
        #expect(words.contains("compares the laps of “a”, and those of “b”") && !words.contains("left out"))
        editor.edit("Mark") { $0.coaching?.lapMarks = [LapMark(time: 1, reason: .traffic)] }
        #expect(editor.changeOverWords(of: files[1].id).hasSuffix("laps left out on it in this video go."))
        let marked = editor.project.coaching

        let undo = UndoManager()
        undo.groupsByEvent = false
        editor.undoManager = undo
        group(editor) { editor.changeComparison(of: files[1].id, name: "Change Compared File") }
        #expect(editor.project.coaching == CoachingSettings(dataInputID: files[1].id))
        // Taken back, the other file has its comparison and its marks again.
        undo.undo()
        editor.syncFromDocument()
        #expect(editor.project.coaching == marked && marked?.hasMarks == true)
        undo.redo()
        editor.syncFromDocument()
        // A comparison of a file that is gone stands in no other's way.
        group(editor) { editor.edit("Delete Input") { $0.inputs.removeAll { $0.id == files[1].id } } }
        #expect(editor.comparison(of: files[0].id) == CoachingSettings(dataInputID: files[0].id))
    }

    /// A lap chosen before is only said to be missing once the file has been read without it.
    @Test func aLapIsNotMissingWhileItsFileIsRead() async throws {
        defer { leaveNothing() }
        func lost(_ editor: EditorModel, _ reference: CoachingSettings.Reference) throws -> String? {
            let input = try #require(editor.project.dataInputs.first)
            let laps = editor.sessions[input.id].map(CoachingContent.completeLaps) ?? []
            return ComparedWithPicker(
                source: ProjectCoachingSource(editor: editor, of: input.id), input: input, laps: laps,
                reference: .constant(reference)
            ).lost
        }
        let unread = EditorModel(document: ProjectDocument(), fileURL: nil)
        unread.edit("Add Data") {
            $0.inputs = [Input(label: "a", source: MediaReference(path: "/nowhere/a.csv"), kind: .data(.init()))]
        }
        #expect(try lost(unread, .lap(3)) == "Lap 3" && lost(unread, .sessionBest) == nil)
        let url = try laps()
        let editor = try await video { $0.addDataInput(at: url) }
        defer { LogbookModel.shared.entries.filter { $0.file.path == url.path }.forEach { leaveNothing($0) } }
        #expect(try lost(editor, .lap(3)) == nil && lost(editor, .lap(9)) == "Lap 9, which is not in the file")
    }

    /// An alert about something else does not make a choice read, nor does it stand for a failure to read it.
    @Test func anAlertIsNoAnswerToWhetherTheChoiceIsRead() async throws {
        defer { leaveNothing() }
        let url = try laps()
        let editor = try await video { $0.addDataInput(at: url) }
        defer { LogbookModel.shared.entries.filter { $0.file.path == url.path }.forEach { leaveNothing($0) } }
        let id = try #require(editor.project.dataInputs.first?.id)
        editor.errorMessage = "The template could not be saved"
        group(editor) { editor.changeComparison(of: id, name: "Change Comparison") { $0.reference = .lap(3) } }
        #expect(!editor.comparisonIsRead && !editor.comparisonFailed)
        try await wait("not read again") { editor.comparisonIsRead }
    }
}

@MainActor
@Suite("What the corner clips are said to be (#937)")
struct CornerExportWordsTests {
    @Test func noCornersToWriteSaysWhy() {
        func words(_ corners: CornerExportList, _ only: Bool) -> String {
            ExportSheet.words(for: corners, onlyOpportunities: only, retime: "")
        }
        #expect(words(CornerExportList(), true).contains("lost no time"))
        #expect(words(CornerExportList(outside: 2), true).hasSuffix("lost time are outside this video."))
        #expect(words(CornerExportList(outside: 2), false).hasSuffix("this lap’s are outside this video."))
        let turn = CornerExport(index: 1, label: "1", range: 0...3, timeLost: 1)
        #expect(words(CornerExportList(files: [turn], outside: 1), true).hasPrefix("Writes 1 file: Turn 1, each"))
    }
}
