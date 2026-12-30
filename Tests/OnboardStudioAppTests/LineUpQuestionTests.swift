import Foundation
import MediaKit
import ProjectModel
import Testing

@testable import OnboardStudioApp

/// The question a video of an earlier version asks of its session's other logger, and what each answer does to the video
/// and to the Logbook (#936).
extension LoggerFollowingTests {
    /// A video of `entry` whose logger lies `offset` beside the first, as a version before schema 24 saved it, opened now.
    private func earlierVideo(of entry: LogbookEntry, at offset: Double?, undo: UndoManager) async throws -> EditorModel
    {
        var project = Project()
        let files = [entry.file, try #require(entry.furtherFiles.first)]
        for (index, file) in files.enumerated() {
            var settings = DataInputSettings()
            settings.importerID = "racerender-csv"
            if index == 0 { settings.logbookEntryID = entry.id } else { settings.joinedLogbookEntryID = entry.id }
            let start = index == 0 ? 30 : offset.map { 30 - $0 } ?? 0
            project.inputs.append(
                Input(
                    label: index == 0 ? "gps" : "ecu", source: MediaReference(path: file.path),
                    kind: .data(settings), sync: SyncSettings(startPositionInInput: start)))
        }
        project.schemaVersion = 23
        let document = ProjectDocument()
        document.project = try Project.decode(project.encoded())
        let editor = EditorModel(document: document, fileURL: nil)
        editor.undoManager = undo
        undo.groupsByEvent = false
        editor.scheduleCompile()
        try await wait("the files are not read") { editor.sessions.count == 2 && editor.compileReads == nil }
        editor.lookForMappingOffers()
        try await wait("not known as the Logbook's files") { editor.mapping.sessionFiles.count == 2 }
        return editor
    }

    private func step(_ undo: UndoManager, _ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    @Test func anEarlierVideoTakesTheLogbooksLineUp() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let undo = UndoManager()
        let editor = try await earlierVideo(of: session(Self.byRPM), at: 15, undo: undo)
        #expect(abs(try offset(in: editor) - 15) < 1e-6, "asked, it is as it was saved")
        let question = try #require(editor.lineUpQuestion)
        #expect(question.own != nil && editor.processingQuestion == nil)
        step(undo) { editor.takeLogbookLineUp(question) }
        #expect(undo.undoMenuItemTitle == "Undo Use the Logbook’s Line-Up")
        #expect(try editor.lineUpQuestion == nil && abs(offset(in: editor) - 17.5) < 1e-6)
        undo.undo()
        editor.syncFromDocument()
        #expect(try abs(offset(in: editor) - 15) < 1e-6 && editor.lineUpQuestion == nil, "Undo asks again")
    }

    /// The session takes the video's, which stays where it is. With no Logbook window the step waits for its Undo, and
    /// takes back the line-up alone.
    @Test(arguments: [true, false]) func theSessionTakesAnEarlierVideosLineUp(isLinedUp: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = LogbookModel.shared
        let window = model.windowUndo
        defer { model.windowUndo = window }
        model.windowUndo = nil
        let (entry, undo) = (try session(isLinedUp ? Self.byRPM : nil), UndoManager())
        let editor = try await earlierVideo(of: entry, at: 15, undo: undo)
        let before = editor.project.inputs.map(\.sync)
        let question = try #require(editor.lineUpQuestion)
        #expect((question.logbooks == nil) == !isLinedUp)
        step(undo) { editor.saveLineUpToSession(question) }
        let saved = try #require(try ecu(entry).lineUp)
        #expect(abs(saved.offset - 15) < 1e-6 && saved.origin == .byHand)
        #expect(editor.project.inputs.map(\.sync) == before && editor.lineUpQuestion == nil)
        #expect(editor.project.takesLineUpFromLogbook(question.input))
        #expect(editor.statusMessage?.contains("has this video’s line-up now") == true)

        // Noted since, the session keeps its notes.
        var noted = try #require(model.entry(id: entry.id))
        noted.notes = "Windy"
        try AppLogbook.shared.save(noted)
        let logbookUndo = UndoManager()
        model.takeUndo(logbookUndo)
        #expect(logbookUndo.undoMenuItemTitle == "Undo Line Up line-up-ecu.csv")
        logbookUndo.undo()
        #expect(try ecu(entry).lineUp == entry.furtherFiles[0].lineUp && model.entry(id: entry.id)?.notes == "Windy")
        try await tell(editor)
        #expect(abs(try offset(in: editor) - (isLinedUp ? 17.5 : 15)) < 1e-6)
        logbookUndo.redo()
        #expect(abs(try #require(try ecu(entry).lineUp).offset - 15) < 1e-6)
        // Lined up otherwise since, that is not taken away.
        let since = LoggerLineUp(offset: 20, origin: .byHand)
        #expect(model.lineUpLogger(.init(entry: entry, file: try ecu(entry)), as: since, undo: nil))
        logbookUndo.undo()
        #expect(try ecu(entry).lineUp == since && model.loggers.waitingForUndo.isEmpty)
    }

    /// With its window open it is a step like any other there.
    @Test func savedWithTheLogbookOpenItIsAStepThere() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, logbookUndo) = (LogbookModel.shared, UndoManager())
        let window = model.windowUndo
        defer { model.windowUndo = window }
        model.windowUndo = logbookUndo
        logbookUndo.groupsByEvent = false
        let (entry, undo) = (try session(Self.byRPM), UndoManager())
        let editor = try await earlierVideo(of: entry, at: 15, undo: undo)
        let question = try #require(editor.lineUpQuestion)
        step(logbookUndo) { step(undo) { editor.saveLineUpToSession(question) } }
        #expect(logbookUndo.undoMenuItemTitle == "Undo Line Up line-up-ecu.csv")
        #expect(model.loggers.waitingForUndo.isEmpty)
        logbookUndo.undo()
        #expect(try ecu(entry).lineUp == Self.byRPM)
    }

    /// The file gone from the session, the Logbook cannot take it: the video stays as it is, and is still asked.
    @Test func whatTheLogbookCannotTakeLeavesTheVideo() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (entry, undo) = (try session(Self.byRPM), UndoManager())
        let editor = try await earlierVideo(of: entry, at: 15, undo: undo)
        let (question, before) = (try #require(editor.lineUpQuestion), editor.project)
        // Behind the model's back, as another copy of the app would.
        var bare = entry
        bare.furtherFiles = []
        try AppLogbook.shared.save(bare)
        step(undo) { editor.saveLineUpToSession(question) }
        #expect(editor.project == before && editor.statusMessage == LoggerFollowingWording.notSaved)
    }

    /// Closing the question, or placing the file, keeps the video's own and is remembered with no step for it.
    @Test func closedOrPlacedItKeepsItsOwn() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session(Self.byRPM)
        let undo = UndoManager()
        let closed = try await earlierVideo(of: entry, at: 15, undo: undo)
        closed.keepOwnLineUp(try #require(closed.lineUpQuestion))
        #expect(try closed.lineUpQuestion == nil && !undo.canUndo && abs(offset(in: closed) - 15) < 1e-6)
        #expect(!(try Project.decode(closed.document.project.encoded())).hasUnansweredLineUp)

        let placed = try await earlierVideo(of: entry, at: 15, undo: undo)
        let (own, id) = (placed.project.dataInputs[0].id, placed.project.dataInputs[1].id)
        step(undo) { placed.updateInput(own) { $0.sync.startPositionInInput = 31 } }
        #expect(placed.lineUpQuestion != nil, "the session's own file moved")
        step(undo) { placed.updateInput(id) { $0.sync.startPositionInInput = 9 } }
        #expect(placed.lineUpQuestion == nil)
        undo.undo()
        placed.syncFromDocument()
        #expect(placed.lineUpQuestion == nil, "Undo asks again")
    }

    /// Where adding it left it, with nothing in the Logbook either, nobody lined it up.
    @Test func whatNobodyLinedUpIsNotAskedAbout() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try await earlierVideo(of: session(nil), at: nil, undo: UndoManager())
        #expect(editor.lineUpQuestion == nil && editor.project.hasUnansweredLineUp)
    }
}
