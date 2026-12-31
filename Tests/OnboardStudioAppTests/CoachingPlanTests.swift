import AppKit
import Importers
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// The plan for next time, which is the circuit's alone (#937): made and changed in the Coaching window with a video or
/// without, taken back there and in the Logbook, and never written in a project.
@MainActor
@Suite("The plan belongs to the circuit (#937)", .serialized)
struct CoachingPlanTests {
    let key: String
    private let directory = FileManager.default.temporaryDirectory.appending(path: "plan-\(UUID().uuidString)")
    var model: LogbookModel { .shared }
    var kept: NextSessionPlan? { TrackLibrary.app.definition(id: key)?.plan }
    /// The fixture laps, driven at a circuit that is this suite's alone.
    let laps: URL

    init() throws {
        try AppTestSupport.requireOwnFolders()
        // Edit ▸ Undo is told of steps dropped, and asks the app for its key window.
        _ = NSApplication.shared
        // Anglesey. The suites share the library and run in between where a test here waits, so what it keeps for the
        // circuit must be nobody else's: the fixture's own circuit may be another's at any time.
        key = "Q4763391"
        laps = directory.appending(path: "laps-at-circuit.csv")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.moved(Self.fixture(".circuit/coaching-laps-at-circuit.csv"), to: key)
            .write(to: laps, atomically: true, encoding: .utf8)
        try #require(CircuitCatalog.identify(FormatDetector.importSession(at: laps))?.circuit.id == key)
        try #require(TrackLibrary.app.definition(id: key) == nil, "another suite keeps something for the circuit")
    }

    /// The laps at Thunderhill in `file`, as far from the circuit `id` as they were from there.
    private static func moved(_ file: URL, to id: String) throws -> String {
        let from = try #require(CircuitCatalog.circuit(id: "Q7799154"))
        let place = try #require(CircuitCatalog.circuit(id: id))
        let wider = cos(from.latitude * .pi / 180) / cos(place.latitude * .pi / 180)
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map { line in
            var cells = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard cells.count > 3, let latitude = Double(cells[1]), let longitude = Double(cells[2]) else {
                return String(line)
            }
            cells[1] = String(format: "%.6f", latitude - from.latitude + place.latitude)
            cells[2] = String(format: "%.6f", (longitude - from.longitude) * wider + place.longitude)
            return cells.joined(separator: ",")
        }
        .joined(separator: "\n") + "\n"
    }

    /// When its sessions were driven, which no other suite's were: without a date one can go on another suite's day.
    private static let day = Date(timeIntervalSince1970: 1_010_000_000)

    /// Each test ends with it: the library, the logbook and the disk as they were before.
    func leaveNothing(_ entries: LogbookEntry...) {
        try? TrackLibrary.app.remove(id: key)
        entries.forEach { try? AppLogbook.shared.remove(id: $0.id) }
        Set(entries.compactMap(\.trackDayID)).forEach { try? AppLogbook.shared.removeDay(id: $0) }
        try? FileManager.default.removeItem(at: directory)
        model.reload()
    }

    static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/\(name)")
    }

    static func plan(_ texts: String...) -> NextSessionPlan {
        NextSessionPlan(
            experiments: texts.map { PlannedExperiment(cornerLabel: "4", text: $0) }, fromLap: 2,
            referencePhrase: "your session best")
    }

    func manager() -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        return undo
    }

    /// Runs `body` with the Logbook's window there, or not, and nothing in between: the other suites have a window of
    /// theirs, or none.
    func with(logbook: UndoManager?, _ body: () throws -> Void) rethrows {
        let window = model.windowUndo
        defer { model.windowUndo = window }
        model.windowUndo = logbook
        try body()
    }

    /// One group of steps, as an event of the app is.
    func group(_ undo: UndoManager, _ body: () throws -> Void) rethrows {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        try body()
    }

    /// Changes the plan with the Logbook's window there or not.
    func save(
        _ plan: NextSessionPlan, _ name: String = "Make Plan", undo: UndoManager, logbook: UndoManager? = nil
    ) throws {
        try with(logbook: logbook) { try model.savePlan(plan, for: key, name: name, undo: undo) }
    }

    /// An open document whose Undo is `undo`, for as long as `body` runs.
    private func withDocument(_ undo: UndoManager, _ body: (NSDocument) throws -> Void) rethrows {
        let document = NSDocument()
        document.undoManager = undo
        NSDocumentController.shared.addDocument(document)
        defer { NSDocumentController.shared.removeDocument(document) }
        try body(document)
    }

    /// A change of the document that is no plan's.
    @MainActor private final class Edits {
        func make(in undo: UndoManager) {
            undo.registerUndo(withTarget: self) { [weak undo] edits in
                MainActor.assumeIsolated { undo.map(edits.make) }
            }
            undo.setActionName("Edit")
        }
    }

    private func entry(_ fixture: String = "coaching-laps.csv", at circuit: String?) throws -> LogbookEntry {
        let url = directory.appending(path: "laps.csv")
        // Its own bytes, so that each test's is a session of its own.
        try (Data(contentsOf: Self.fixture(fixture)) + Data("# \(directory.path)\n".utf8)).write(to: url)
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv",
            circuitID: circuit, car: "Red")
        entry.date = Self.day
        try AppLogbook.shared.save(entry)
        model.reload()
        return try #require(model.entry(id: entry.id))
    }

    /// A video of a data file that is in no logbook.
    func video(_ file: URL, plan: NextSessionPlan? = nil) async throws -> EditorModel {
        var project = Project()
        project.plan = plan
        var settings = DataInputSettings()
        settings.importerID = "racerender-csv"
        project.inputs = [
            Input(
                label: "laps", source: MediaReference(path: file.path), kind: .data(settings),
                sync: .identity)
        ]
        let document = ProjectDocument()
        document.project = try Project.decode(project.encoded())
        let editor = EditorModel(document: document, fileURL: nil)
        editor.undoManager = manager()
        editor.scheduleCompile()
        for _ in 0..<500 where editor.sessions.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!editor.sessions.isEmpty, "the file is not read")
        return editor
    }

    // MARK: - Undo

    /// The Coaching window's change is a step of the Logbook's Undo too, and is taken back once.
    @Test func aPlanIsTakenBackInEitherWindow() throws {
        defer { leaveNothing() }
        let (coaching, logbook) = (manager(), manager())
        let plan = Self.plan("Brake later")
        let all = [coaching, logbook]
        try save(plan, undo: coaching, logbook: logbook)
        #expect(kept == plan && model.plans[key] == plan)
        #expect(all.allSatisfy { $0.undoMenuItemTitle == "Undo Make Plan" })

        logbook.undo()
        #expect(kept == nil && !coaching.canUndo && !logbook.canUndo, "a second Undo would undo nothing")
        #expect(logbook.redoMenuItemTitle == "Redo Make Plan" && !coaching.canRedo)
        // Made again, it is a step of both again.
        logbook.redo()
        #expect(kept == plan && all.allSatisfy { $0.undoMenuItemTitle == "Undo Make Plan" })
        coaching.undo()
        #expect(kept == nil && !logbook.canUndo && !logbook.canRedo && coaching.canRedo)
    }

    /// Two changes taken back one by one in one window leave the first in the other until it is taken back.
    @Test func stepsAreTakenBackInOrderAcrossTheWindows() throws {
        defer { leaveNothing() }
        let (coaching, logbook) = (manager(), manager())
        let (first, second) = (Self.plan("Brake later"), Self.plan("Brake later", "Look up"))
        for (plan, name) in [(first, "Make Plan"), (second, "Add to Plan")] {
            try save(plan, name, undo: coaching, logbook: logbook)
        }
        coaching.undo()
        #expect(kept == first && logbook.undoMenuItemTitle == "Undo Make Plan" && !logbook.canRedo)
        logbook.undo()
        #expect(kept == nil && !coaching.canUndo)
        #expect(!coaching.canRedo, "to redo the second would bring the first back too")
        #expect(logbook.canRedo)
    }

    /// What was changed on the circuit's card since is not written over by an Undo in the Coaching window.
    @Test func aStepFromBeforeAChangeMadeElsewhereIsGone() throws {
        defer { leaveNothing() }
        let (coaching, logbook) = (manager(), manager())
        try save(Self.plan("Brake later"), undo: coaching, logbook: logbook)
        let changed = Self.plan("Brake at the 2 board")
        try save(changed, "Edit Plan", undo: logbook, logbook: logbook)
        #expect(!coaching.canUndo && kept == changed)
        #expect(logbook.undoMenuItemTitle == "Undo Edit Plan")
        logbook.undo()
        #expect(logbook.undoMenuItemTitle == "Undo Make Plan")
        logbook.undo()
        #expect(kept == nil)
    }

    /// With no Logbook window it can be taken back all the same (#937), and emptied it is no plan.
    @Test func aPlanIsTakenBackWithNoLogbookWindow() throws {
        defer { leaveNothing() }
        let coaching = manager()
        let plan = Self.plan("Brake later")
        try save(plan, undo: coaching)
        try save(plan.removing(plan.experiments[0].id), "Remove from Plan", undo: coaching)
        #expect(kept == nil && model.plans[key] == nil)
        coaching.undo()
        #expect(kept == plan)
        coaching.undo()
        #expect(kept == nil && !coaching.canUndo)
    }

    /// A plan made again in the Logbook does not take away what the video has to redo (review of #1063): a new step
    /// there would. The step is the Logbook's alone then.
    @Test func aRedoLeavesTheOtherWindowsRedo() throws {
        defer { leaveNothing() }
        let (video, logbook, edits) = (manager(), manager(), Edits())
        let plan = Self.plan("Brake later")
        try save(plan, undo: video, logbook: logbook)
        logbook.undo()
        group(video) { edits.make(in: video) }
        video.undo()
        #expect(video.redoMenuItemTitle == "Redo Edit")
        logbook.redo()
        #expect(kept == plan && logbook.undoMenuItemTitle == "Undo Make Plan")
        #expect(video.redoMenuItemTitle == "Redo Edit" && !video.canUndo)
        video.redo()
        #expect(video.undoMenuItemTitle == "Undo Edit" && kept == plan)
        // With nothing to redo in the video, the next one is a step of both again.
        logbook.undo()
        logbook.redo()
        #expect(kept == plan && video.undoMenuItemTitle == "Undo Make Plan")
    }
}

// MARK: - Nothing to save in the video

extension CoachingPlanTests {
    /// An edit of the video in the same group as a plan is a change to save, whichever came first.
    @Test func anEditBesideAPlanIsStillToBeSaved() throws {
        defer { leaveNothing() }
        let (undo, edits) = (manager(), Edits())
        try withDocument(undo) { document in
            try group(undo) {
                edits.make(in: undo)
                try save(Self.plan("Brake later"), undo: undo)
            }
            #expect(document.isDocumentEdited, "the edit would be lost")
            undo.undo()
            #expect(!document.isDocumentEdited && kept == nil && !undo.canUndo)
            undo.redo()
            #expect(document.isDocumentEdited && kept != nil)
            undo.undo()
            try group(undo) {
                try save(Self.plan("Brake later"), undo: undo)
                edits.make(in: undo)
            }
            #expect(document.isDocumentEdited)
            undo.undo()
            #expect(!document.isDocumentEdited)
        }
    }

    /// As the app has it, where an event's group is opened by the first step in it: a plan has a group of its own, which
    /// is closed at once, and leaves none open for an edit after it in the same event to join.
    @Test func aPlanHasAGroupOfItsOwnInAnEvent() throws {
        defer { leaveNothing() }
        let (undo, edits) = (UndoManager(), Edits())
        try withDocument(undo) { document in
            try save(Self.plan("Brake later"), undo: undo)
            try save(Self.plan("Brake later", "Look up"), "Add to Plan", undo: undo)
            #expect(undo.groupingLevel == 0 && undo.groupsByEvent && !document.isDocumentEdited)
            // An event's group is AppKit's to close, with the event: the edit's is one of the test's own.
            undo.groupsByEvent = false
            group(undo) { edits.make(in: undo) }
            #expect(document.isDocumentEdited)
            undo.undo()
            #expect(!document.isDocumentEdited && undo.undoMenuItemTitle == "Undo Add to Plan")
            undo.undo()
            #expect(!document.isDocumentEdited && kept?.experiments.count == 1)
            undo.redo()
            #expect(!document.isDocumentEdited && kept?.experiments.count == 2)
            undo.redo()
            #expect(document.isDocumentEdited)
        }
    }

    /// Two plans in one group are counted back neither once nor twice, nor when they are taken back.
    @Test func twoPlansInOneGroupAreNotCountedBackTwice() throws {
        defer { leaveNothing() }
        let (undo, edits) = (manager(), Edits())
        try withDocument(undo) { document in
            group(undo) { edits.make(in: undo) }
            try group(undo) {
                try save(Self.plan("Brake later"), undo: undo)
                try save(Self.plan("Look up"), "Edit Plan", undo: undo)
            }
            #expect(document.isDocumentEdited)
            undo.undo()
            #expect(document.isDocumentEdited && kept == nil, "the edit is still to be saved")
            undo.undo()
            #expect(!document.isDocumentEdited)
        }
    }

    /// Undone past what was saved, the video differs from its file, and a plan made then does not hide it.
    @Test func aPlanDoesNotHideAnUndoPastTheSave() throws {
        defer { leaveNothing() }
        let (undo, edits) = (manager(), Edits())
        try withDocument(undo) { document in
            group(undo) { edits.make(in: undo) }
            document.updateChangeCount(.changeCleared)
            undo.undo()
            #expect(document.isDocumentEdited)
            try save(Self.plan("Brake later"), undo: undo)
            #expect(document.isDocumentEdited)
            group(undo) { edits.make(in: undo) }
            #expect(document.isDocumentEdited, "one edit on is not the file either")
            undo.undo()
            undo.undo()
            #expect(document.isDocumentEdited && kept == nil)
        }
    }
}

// MARK: - What Coaching reads

extension CoachingPlanTests {
    @Test func aSessionsPlanNeedsNoVideo() throws {
        let entry = try entry(at: key)
        defer { leaveNothing(entry) }
        let source = LogbookCoachingSource(entry: entry)
        let undo = manager()
        #expect(source.planCircuitName != nil && source.circuitPlan == nil)
        let plan = Self.plan("Brake later")
        with(logbook: nil) { source.savePlan(plan, name: "Make Plan", undo: undo) }
        #expect(source.circuitPlan == plan && kept == plan && undo.undoMenuItemTitle == "Undo Make Plan")
    }

    /// A plan made with a video in front is the circuit's: nothing in the project changes, nor is there anything to
    /// save, and it is a step of the video's Undo, which is the Coaching window's.
    @Test func aVideosPlanIsTheCircuitsAlone() async throws {
        defer { leaveNothing() }
        let editor = try await video(laps)
        let undo = try #require(editor.undoManager)
        let source = ProjectCoachingSource(editor: editor)
        let before = editor.project
        let plan = Self.plan("Brake later")
        #expect(source.planKey == key)
        let input = try #require(before.dataInputs.first)
        func save(_ plan: NextSessionPlan, _ name: String) {
            with(logbook: nil) { source.savePlan(plan, name: name, undo: nil) }
        }
        withDocument(undo) { document in
            save(plan, "Make Plan")
            #expect(kept == plan && source.circuitPlan == plan && editor.project == before)
            #expect(!document.isDocumentEdited && undo.undoMenuItemTitle == "Undo Make Plan")
            undo.undo()
            #expect(!document.isDocumentEdited && kept == nil && source.circuitPlan == nil)
            undo.redo()
            #expect(!document.isDocumentEdited && kept == plan)
            // A change of the video is one to save as ever, and taken back it is none.
            group(undo) {
                editor.edit("Change Coaching Lap") { $0.coaching = CoachingSettings(dataInputID: input.id, lap: 2) }
            }
            save(plan.addingLine(), "Add to Plan")
            #expect(document.isDocumentEdited)
            undo.undo()
            #expect(document.isDocumentEdited)
            undo.undo()
            editor.syncFromDocument()
            #expect(!document.isDocumentEdited && editor.project == before)
        }
    }

    /// With no known circuit there is no plan to make. What a video from before had planned is still shown, and stays in
    /// its file.
    @Test func withNoCircuitThereIsNoPlan() async throws {
        defer { leaveNothing() }
        let old = Self.plan("Brake later")
        let editor = try await video(Self.fixture("coaching-laps.csv"), plan: old)
        let source = ProjectCoachingSource(editor: editor)
        #expect(source.planKey == nil && source.planCircuitName == nil && source.circuitPlan == nil)
        #expect(source.planWithoutCircuit == old && source.circuitChoice == .inspector)
        #expect(!source.savePlan(Self.plan("Look up"), name: "Make Plan", undo: nil))
        #expect(editor.project.plan == old && editor.undoManager?.canUndo == false)
        // The circuit chosen, the plan there is the circuit's.
        let input = try #require(editor.project.dataInputs.first)
        group(try #require(editor.undoManager)) {
            editor.updateInput(input.id, name: "Set Circuit") { $0.changeDataSettings { $0.circuitID = key } }
        }
        #expect(source.planKey == key && source.planWithoutCircuit == nil && editor.project.plan == old)
    }

    @Test func aSessionWithNoCircuitSaysWhereToChooseIt() throws {
        var entry = try entry(at: nil)
        defer { leaveNothing(entry) }
        let source = LogbookCoachingSource(entry: entry)
        #expect(source.planKey == nil && source.circuitChoice == .logbook)
        #expect(source.planNeedsCircuit.contains("track day in the Logbook"))
        #expect(!source.savePlan(Self.plan("Brake later"), name: "Make Plan", undo: nil))
        // Chosen there while the window is open on the session, a plan can be made at once.
        entry.circuitID = key
        try AppLogbook.shared.save(entry)
        model.reload()
        #expect(source.planKey == key)
        with(logbook: nil) { source.savePlan(Self.plan("Brake later"), name: "Make Plan", undo: nil) }
        #expect(source.circuitPlan == kept && kept != nil)
    }

    /// A plan saved a minute ago is not from last time, whatever has been changed on the page since.
    @Test func onlyAnEarlierDaysPlanIsLastTimes() throws {
        defer { leaveNothing() }
        let plan = Self.plan("Brake later")
        #expect(PlanWording.heading(plan, now: plan.made) == "Saved plan")
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: plan.made))
        #expect(PlanWording.heading(plan, now: tomorrow) == "Planned last time")
    }

    @Test func aPlanSaysWhatItWasMadeFrom() {
        defer { leaveNothing() }
        var plan = Self.plan("Brake later")
        let day = plan.made.formatted(date: .abbreviated, time: .omitted)
        #expect(
            PlanWording.provenance(plan, circuit: "Sonoma Raceway")
                == "Made \(day) from lap 2 against your session best. Kept for Sonoma Raceway.")
        plan.fromLap = nil
        #expect(PlanWording.provenance(plan, circuit: nil) == "Made \(day).")
    }
}
