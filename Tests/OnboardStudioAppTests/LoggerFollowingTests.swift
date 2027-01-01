import AppKit
import Importers
import MediaKit
import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// A video of a session with a second logger (#936), in an editor that no window shows. The pair of files is the invented
/// one of Line Up with…, whose ECU's second 0 is the logger's second 17.5.
@MainActor
@Suite("A video follows how its session's loggers are lined up (#936)", .serialized)
struct LoggerFollowingTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    static let byRPM = LoggerLineUp(offset: 17.5, origin: .match(role: "rpm", score: 1))
    let directory = FileManager.default.temporaryDirectory.appending(path: "following-\(UUID().uuidString)")

    /// A session of the Logbook with the ECU's file, lined up as `lineUp`.
    func session(_ lineUp: LoggerLineUp?) throws -> LogbookEntry {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/.line-up")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = try ["line-up-logger.csv", "line-up-ecu.csv"].map { name in
            // Its own bytes, so that each test's is a session of its own.
            let url = directory.appending(path: name)
            try (Data(contentsOf: fixtures.appending(path: name)) + Data("# \(directory.path)\n".utf8)).write(to: url)
            return url
        }
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: files[0]), file: files[0], importerID: "racerender-csv",
            circuitID: nil, car: "Red")
        var ecu = try ProjectLogbook.furtherFile(at: files[1], importerID: nil)
        ecu.lineUp = lineUp
        entry.furtherFiles = [ecu]
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        return try #require(LogbookModel.shared.entry(id: entry.id))
    }

    /// New Video of the session, once everything in it has been read.
    func video(of entry: LogbookEntry, undo: UndoManager) async throws -> EditorModel {
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        editor.undoManager = undo
        PendingLogbookOpen.shared.request = LogbookOpenRequest(entry: entry)
        EditorView.openFromLogbook(into: editor, openWindow: EnvironmentValues().openWindow)
        try await wait("the files are not read") {
            editor.sessions.count == editor.project.dataInputs.count && !editor.addedDataIsPending
                && editor.compileReads == nil
        }
        return editor
    }

    func wait(_ what: Comment, until isDone: () -> Bool) async throws {
        for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(isDone(), what)
    }

    /// The Logbook changed, as the video's window tells its editor, which follows once no compile is under way.
    func tell(_ editor: EditorModel) async throws {
        editor.syncFromDocument()
        try await wait("still compiling") { editor.compileReads == nil }
        editor.logbookChanged()
    }

    /// How much later the ECU's file shows a moment than the session's own does, by the video's syncs.
    func offset(in editor: EditorModel) throws -> Double {
        let data = editor.project.dataInputs
        try #require(data.count == 2)
        return data[0].sync.inputTime(forProjectTime: 5) - data[1].sync.inputTime(forProjectTime: 5)
    }

    func ecu(_ entry: LogbookEntry) throws -> LogbookEntry.SourceFile {
        try #require(LogbookModel.shared.entry(id: entry.id)?.furtherFiles.first)
    }

    @Test func aNewVideoBringsItsLinedUpLoggerAndFollowsIt() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (entry, undo, logbookUndo) = (try session(Self.byRPM), UndoManager(), UndoManager())
        let editor = try await video(of: entry, undo: undo)
        #expect(editor.project.dataInputs.map(\.label) == ["line-up-logger", "line-up-ecu"])
        let id = try #require(editor.project.dataInputs.last?.id)
        let settings = try #require(editor.project.input(id)?.dataSettings)
        #expect(settings.isOtherLogger && settings.followsLogbookLineUp)
        #expect(settings.logbookMapping != nil && settings.followsLogbookProcessing)
        #expect(abs(try offset(in: editor) - 17.5) < 1e-6)
        #expect(editor.lineUpSources(of: try #require(editor.project.input(id))) == [.logbook, .own])
        if case .ready = editor.lineUpChoice(for: id) { Issue.record("It is lined up here and in the Logbook") }

        // Every way the Logbook has of changing it reaches the video, and so does its Undo.
        let model = LogbookModel.shared
        logbookUndo.groupsByEvent = false
        func follows(_ seconds: Double, _ what: Comment) async throws {
            try await tell(editor)
            #expect(abs(try offset(in: editor) - seconds) < 0.06, what)
        }
        let request = LoggerByHandRequest(entry: entry, file: try ecu(entry))
        logbookUndo.beginUndoGrouping()
        #expect(model.lineUpLogger(request, as: .init(offset: 20, origin: .byHand), undo: logbookUndo))
        logbookUndo.endUndoGrouping()
        try await follows(20, "by hand")
        #expect(editor.statusMessage?.contains("moved 2.50 s later") == true, "\(editor.statusMessage ?? "")")
        #expect(editor.loggerStanding(of: try #require(editor.project.input(id))).source == .logbook)
        logbookUndo.beginUndoGrouping()
        await model.lineUpLogger(try ecu(entry).contentHash, of: entry.id, by: .throttle, undo: logbookUndo)
        logbookUndo.endUndoGrouping()
        try await follows(17.5, "by a channel")
        logbookUndo.beginUndoGrouping()
        model.clearLineUp(of: try ecu(entry), on: entry.id, undo: logbookUndo)
        logbookUndo.endUndoGrouping()
        try await follows(17.5, "cleared, it stays")
        let input = try #require(editor.project.input(id))
        #expect(editor.loggerStanding(of: input) == .notLinedUp(last: input.dataSettings?.logbookLineUp))
        logbookUndo.undo()
        #expect(try ecu(entry).lineUp?.offset == input.dataSettings?.logbookLineUp?.offset)
        try await follows(17.5, "clearing it undone")
        logbookUndo.undo()
        try await follows(20, "the channel undone")
        logbookUndo.undo()
        try await follows(17.5, "by hand undone")
        #expect(try ecu(entry).lineUp == Self.byRPM)
    }

    @Test func theVideosOwnLineUpIsAStepOfUndoAndIsNotTouched() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (entry, undo) = (try session(Self.byRPM), UndoManager())
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        let editor = try await video(of: entry, undo: undo)
        undo.endUndoGrouping()
        let id = try #require(editor.project.dataInputs.last?.id)
        func choose(_ source: ProcessingSource) {
            undo.beginUndoGrouping()
            editor.chooseLineUp(source, for: id)
            undo.endUndoGrouping()
        }
        choose(.own)
        #expect(undo.undoMenuItemTitle == "Undo Use This Video’s Own Line-Up")
        if case .unavailable(let why) = editor.lineUpChoice(for: id) { Issue.record("Not lined up here: \(why)") }
        let model = LogbookModel.shared
        let hand = LoggerLineUp(offset: 20, origin: .byHand)
        #expect(model.lineUpLogger(.init(entry: entry, file: try ecu(entry)), as: hand, undo: nil))
        try await tell(editor)
        #expect(abs(try offset(in: editor) - 17.5) < 1e-6)
        choose(.logbook)
        #expect(undo.undoMenuItemTitle == "Undo Use the Logbook’s Line-Up")
        #expect(abs(try offset(in: editor) - 20) < 1e-6)
        undo.undo()
        editor.syncFromDocument()
        #expect(abs(try offset(in: editor) - 17.5) < 1e-6)
        #expect(editor.document.project.input(id)?.dataSettings?.followsLogbookLineUp == false)
        undo.undo()
        // Following again, it takes what the Logbook says now.
        try await tell(editor)
        #expect(abs(try offset(in: editor) - 20) < 1e-6)
    }

    /// Moving the session's own file moves its logger's in the same step, and Undo both.
    @Test func itMovesWithTheSessionsOwnFileInOneStep() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        let editor = try await video(of: session(Self.byRPM), undo: undo)
        undo.endUndoGrouping()
        let before = editor.project.dataInputs.map(\.sync)
        let own = try #require(editor.project.dataInputs.first?.id)
        undo.beginUndoGrouping()
        editor.updateInput(own) { $0.sync = SyncSettings(startPositionInInput: 40, offsetInProject: 2) }
        undo.endUndoGrouping()
        let after = editor.document.project.dataInputs.map(\.sync)
        #expect(after[1] != before[1])
        #expect(abs(after[0].inputTime(forProjectTime: 5) - after[1].inputTime(forProjectTime: 5) - 17.5) < 1e-6)
        undo.undo()
        #expect(editor.document.project.dataInputs.map(\.sync) == before)
    }

    /// What the inspector has to move a file with: nothing for one that lies as the Logbook has it, the three fields for
    /// the session's own beside it, and for the logger's once its line-up is the video's.
    @Test func aFileThatFollowsHasNoFieldsToMoveItWith() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try await video(of: session(Self.byRPM), undo: UndoManager())
        let (own, id) = (editor.project.dataInputs[0].id, editor.project.dataInputs[1].id)
        func fields(of id: InputID) async throws -> Int {
            let input = try #require(editor.project.input(id))
            let form = Form { InputSyncSection(editor: editor, input: input) }.formStyle(.grouped)
            let window = NSWindow(
                contentRect: CGRect(x: -9_000, y: -9_000, width: 400, height: 700), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.contentViewController = NSHostingController(rootView: form)
            window.orderBack(nil)
            defer { window.close() }
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let content = try #require(window.contentView)
            // Asked to lay itself out: after a `FieldStage` has run the app's event loop in this process and ended it, a
            // window does not do so by itself, and an empty one has no fields either (#1104).
            var (views, quiet) = (0, 0)
            for _ in 0..<500 where quiet < 3 {
                try await Task.sleep(for: .milliseconds(10))
                content.layoutSubtreeIfNeeded()
                let now = all(content).count
                quiet = now > 1 && now == views ? quiet + 1 : 0
                views = now
            }
            try #require(quiet == 3, "the form is not laid out: \(views) views")
            return all(content).count { ($0 as? NSTextField)?.isEditable == true }
        }
        #expect(try await fields(of: id) == 0)
        #expect(try await fields(of: own) == 3)
        editor.chooseLineUp(.own, for: id)
        #expect(try await fields(of: id) == 3)
    }

    /// Given its own line-up, placed by hand and lined up here: three steps of Undo, each by its name.
    @Test func linedUpInTheVideoItIsAStepOfItsOwn() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (entry, undo) = (try session(Self.byRPM), UndoManager())
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        let editor = try await video(of: entry, undo: undo)
        undo.endUndoGrouping()
        let (own, id) = (editor.project.dataInputs[0].id, editor.project.dataInputs[1].id)
        func step(_ body: () -> Void) {
            undo.beginUndoGrouping()
            body()
            undo.endUndoGrouping()
        }
        step { editor.chooseLineUp(.own, for: id) }
        step { editor.updateInput(id, name: "Change Start Position") { $0.sync.startPositionInInput = 5 } }
        #expect(undo.undoMenuItemTitle == "Undo Change Start Position")
        try await wait("still compiling") { editor.compileReads == nil }
        undo.beginUndoGrouping()
        editor.lineUp(id, with: own, by: .rpm)
        try await wait("not lined up") { editor.statusMessage?.hasPrefix("Lined up by RPM") == true }
        undo.endUndoGrouping()
        #expect(undo.undoMenuItemTitle == "Undo Line Up Data File")
        #expect(abs(try offset(in: editor) - 17.5) < 0.06)
        undo.undo()
        #expect(undo.undoMenuItemTitle == "Undo Change Start Position")
        #expect(editor.document.project.input(id)?.sync.startPositionInInput == 5)
    }

    /// One that is not lined up is not read with the session, and does not come along.
    @Test func aLoggerThatIsNotLinedUpStaysOut() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try await video(of: session(nil), undo: UndoManager())
        #expect(editor.project.dataInputs.map(\.label) == ["line-up-logger"])
    }

    @Test func aLoggerWhoseFileHasGoneIsSaid() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session(Self.byRPM)
        try FileManager.default.removeItem(at: directory.appending(path: "line-up-ecu.csv"))
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        editor.addSessionLoggers(of: entry)
        #expect(editor.project.dataInputs.isEmpty)
        #expect(editor.statusMessage?.contains("“line-up-ecu.csv”, was not found") == true)
    }

    /// Placed here while the Logbook has no line-up, it is the video's: one made there later leaves it. What the app
    /// does by itself is not that.
    @Test func placedByItsDriverBeforeThereIsALineUpItIsTheVideos() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try session(Self.byRPM)
        let editor = try await video(of: entry, undo: UndoManager())
        let id = try #require(editor.project.dataInputs.last?.id)
        editor.edit("Wait") { $0.useLogbookLineUp(id, copy: nil) }
        editor.updateInput(id, byApp: true) { $0.sync = SyncSettings(startPositionInInput: 2) }
        #expect(editor.project.input(id)?.dataSettings?.followsLogbookLineUp == true)
        editor.updateInput(id) { $0.sync = SyncSettings(startPositionInInput: 3) }
        #expect(editor.project.input(id)?.dataSettings?.followsLogbookLineUp == false)
        try await tell(editor)
        #expect(editor.project.input(id)?.sync == SyncSettings(startPositionInInput: 3))
    }
}

// MARK: - On the timeline

extension LoggerFollowingTests {
    /// Its lane is drawn as that of any data file in the same place: with a bar where it has something in the video, and
    /// empty where the clip, of 3 s, has ended before it begins, 17.5 s in.
    @Test func itHasItsBarOnTheTimelineLikeAnyDataFile() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let editor = try await video(of: session(Self.byRPM), undo: UndoManager())
        let clip = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/test-3s.mp4")
        let input = Input(label: "clip", source: MediaReference(path: clip.path), kind: .video(VideoInputSettings()))
        editor.edit("Add Clip") { $0.inputs.append(input) }
        try await wait("the clip is not read") {
            editor.loaded?.mediaInfo[input.id] != nil && editor.compileReads == nil
        }
        #expect(editor.timelineDuration < 4)
        let (own, id) = (editor.project.dataInputs[0].id, editor.project.dataInputs[1].id)
        func ecu() throws -> Input { try #require(editor.project.input(id)) }
        func lane() throws -> Data {
            let view = DataLaneView(editor: editor, data: try ecu(), width: 600)
            return try #require(NSHostingView.picture(of: view, size: CGSize(width: 600, height: DataLaneView.height)))
        }
        // The clip shows the session's first seconds, and later its thirtieth, when the ECU was running too.
        #expect(abs(editor.dataSpan(of: try ecu()).start - 17.5) < 1e-6)
        let empty = try lane()
        editor.updateInput(own) { $0.sync = SyncSettings(startPositionInInput: 30) }
        #expect(editor.project.takesLineUpFromLogbook(id))
        #expect(try editor.dataSpan(of: ecu()).start < 0)
        let bar = try lane()
        #expect(bar != empty, "It has no bar")
        editor.chooseLineUp(.own, for: id)
        #expect(try lane() == bar, "Drawn another way than a file with a place of its own")
        editor.updateInput(id) { $0.sync = SyncSettings(offsetInProject: 17.5) }
        #expect(try lane() == empty)
    }
}

extension NSHostingView {
    /// The pixels of `view` at `size`, drawn in no window.
    fileprivate static func picture(of view: Content, size: CGSize) -> Data? {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap.tiffRepresentation
    }
}
