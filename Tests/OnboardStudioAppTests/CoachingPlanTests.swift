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
    private let key: String
    private let directory = FileManager.default.temporaryDirectory.appending(path: "plan-\(UUID().uuidString)")
    private var model: LogbookModel { .shared }
    private var kept: NextSessionPlan? { TrackLibrary.app.definition(id: key)?.plan }

    init() throws {
        try AppTestSupport.requireOwnFolders()
        // Edit ▸ Undo is told of steps dropped, and asks the app for its key window.
        _ = NSApplication.shared
        // The fixture laps' circuit.
        let session = try FormatDetector.importSession(at: Self.fixture(".circuit/coaching-laps-at-circuit.csv"))
        key = try #require(CircuitCatalog.identify(session)).circuit.id
        try TrackLibrary.app.forgetPlan(id: key)
        LogbookModel.shared.reload()
    }

    private static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/\(name)")
    }

    private static func plan(_ texts: String...) -> NextSessionPlan {
        NextSessionPlan(
            experiments: texts.map { PlannedExperiment(cornerLabel: "4", text: $0) }, fromLap: 2,
            referencePhrase: "your session best")
    }

    private func manager() -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        return undo
    }

    /// One event of the app, in which each window's Undo closes its groups. The Logbook's window is there for as long,
    /// or is not: other suites run in between, and a step of this one in theirs would drop what they can redo.
    private func step(_ undos: [UndoManager], logbook: UndoManager? = nil, _ body: () throws -> Void) rethrows {
        let window = model.windowUndo
        model.windowUndo = logbook
        undos.forEach { $0.beginUndoGrouping() }
        defer {
            undos.forEach { $0.endUndoGrouping() }
            model.windowUndo = window
        }
        try body()
    }

    private func entry(_ fixture: String = "coaching-laps.csv", at circuit: String?) throws -> LogbookEntry {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "laps.csv")
        // Its own bytes, so that each test's is a session of its own.
        try (Data(contentsOf: Self.fixture(fixture)) + Data("# \(directory.path)\n".utf8)).write(to: url)
        let entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv",
            circuitID: circuit, car: "Red")
        try AppLogbook.shared.save(entry)
        model.reload()
        return try #require(model.entry(id: entry.id))
    }

    /// A video of a data file that is in no logbook.
    private func video(_ fixture: String, plan: NextSessionPlan? = nil) async throws -> EditorModel {
        var project = Project()
        project.plan = plan
        var settings = DataInputSettings()
        settings.importerID = "racerender-csv"
        project.inputs = [
            Input(
                label: "laps", source: MediaReference(path: Self.fixture(fixture).path), kind: .data(settings),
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
        let (coaching, logbook) = (manager(), manager())
        let plan = Self.plan("Brake later")
        let all = [coaching, logbook]
        try step(all, logbook: logbook) { try model.savePlan(plan, for: key, name: "Make Plan", undo: coaching) }
        #expect(kept == plan && model.plans[key] == plan)
        #expect(all.allSatisfy { $0.undoMenuItemTitle == "Undo Make Plan" })

        logbook.undo()
        #expect(kept == nil && !coaching.canUndo && !logbook.canUndo, "a second Undo would undo nothing")
        #expect(logbook.redoMenuItemTitle == "Redo Make Plan" && !coaching.canRedo)
        // Made again, it is a step of both again.
        coaching.beginUndoGrouping()
        logbook.redo()
        coaching.endUndoGrouping()
        #expect(kept == plan && all.allSatisfy { $0.undoMenuItemTitle == "Undo Make Plan" })
        coaching.undo()
        #expect(kept == nil && !logbook.canUndo && !logbook.canRedo && coaching.canRedo)
    }

    /// Two changes taken back one by one in one window leave the first in the other until it is taken back.
    @Test func stepsAreTakenBackInOrderAcrossTheWindows() throws {
        let (coaching, logbook) = (manager(), manager())
        let (first, second) = (Self.plan("Brake later"), Self.plan("Brake later", "Look up"))
        for (plan, name) in [(first, "Make Plan"), (second, "Add to Plan")] {
            try step([coaching, logbook], logbook: logbook) {
                try model.savePlan(plan, for: key, name: name, undo: coaching)
            }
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
        let (coaching, logbook) = (manager(), manager())
        try step([coaching, logbook], logbook: logbook) {
            try model.savePlan(Self.plan("Brake later"), for: key, name: "Make Plan", undo: coaching)
        }
        let changed = Self.plan("Brake at the 2 board")
        try step([logbook], logbook: logbook) {
            try model.savePlan(changed, for: key, name: "Edit Plan", undo: logbook)
        }
        #expect(!coaching.canUndo && kept == changed)
        #expect(logbook.undoMenuItemTitle == "Undo Edit Plan")
        logbook.undo()
        #expect(logbook.undoMenuItemTitle == "Undo Make Plan")
        logbook.undo()
        #expect(kept == nil)
    }

    /// With no Logbook window it can be taken back all the same (#937), and emptied it is no plan.
    @Test func aPlanIsTakenBackWithNoLogbookWindow() throws {
        let coaching = manager()
        let plan = Self.plan("Brake later")
        try step([coaching]) { try model.savePlan(plan, for: key, name: "Make Plan", undo: coaching) }
        try step([coaching]) {
            try model.savePlan(
                plan.removing(plan.experiments[0].id), for: key, name: "Remove from Plan", undo: coaching)
        }
        #expect(kept == nil && model.plans[key] == nil)
        coaching.undo()
        #expect(kept == plan)
        coaching.undo()
        #expect(kept == nil && !coaching.canUndo)
    }

    // MARK: - What Coaching reads

    @Test func aSessionsPlanNeedsNoVideo() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = LogbookCoachingSource(entry: try entry(at: key))
        let undo = manager()
        #expect(source.planCircuitName != nil && source.circuitPlan == nil)
        let plan = Self.plan("Brake later")
        step([undo]) { source.savePlan(plan, name: "Make Plan", undo: undo) }
        #expect(source.circuitPlan == plan && kept == plan && undo.undoMenuItemTitle == "Undo Make Plan")
    }

    /// A plan made with a video in front is the circuit's: nothing in the project changes, nor is there anything to
    /// save, and it is a step of the video's Undo, which is the Coaching window's.
    @Test func aVideosPlanIsTheCircuitsAlone() async throws {
        let editor = try await video(".circuit/coaching-laps-at-circuit.csv")
        let undo = try #require(editor.undoManager)
        let document = NSDocument()
        document.undoManager = undo
        let finding = model.planSteps.document
        defer { model.planSteps.document = finding }
        model.planSteps.document = { $0 === undo ? document : nil }
        /// The document counts a step as it closes, and is told to count it back on the turn after.
        func isEdited() async throws -> Bool {
            try await Task.sleep(for: .milliseconds(20))
            return document.isDocumentEdited
        }
        let source = ProjectCoachingSource(editor: editor)
        let before = editor.project
        let plan = Self.plan("Brake later")
        #expect(source.planKey == key)
        step([undo]) { source.savePlan(plan, name: "Make Plan", undo: nil) }
        #expect(kept == plan && source.circuitPlan == plan && editor.project == before)
        #expect(try await !isEdited() && undo.undoMenuItemTitle == "Undo Make Plan")
        undo.undo()
        #expect(try await !isEdited() && kept == nil && source.circuitPlan == nil)
        undo.redo()
        #expect(try await !isEdited() && kept == plan)
        // A change of the video is one to save as ever, and taken back it is none.
        let input = try #require(editor.project.dataInputs.first)
        step([undo]) {
            editor.edit("Change Coaching Lap") { $0.coaching = CoachingSettings(dataInputID: input.id, lap: 2) }
        }
        step([undo]) { source.savePlan(plan.addingLine(), name: "Add to Plan", undo: nil) }
        #expect(try await isEdited())
        undo.undo()
        #expect(try await isEdited())
        undo.undo()
        editor.syncFromDocument()
        #expect(try await !isEdited())
        #expect(editor.project == before)
    }

    /// With no known circuit there is no plan to make. What a video from before had planned is still shown, and stays in
    /// its file.
    @Test func withNoCircuitThereIsNoPlan() async throws {
        let old = Self.plan("Brake later")
        let editor = try await video("coaching-laps.csv", plan: old)
        let source = ProjectCoachingSource(editor: editor)
        #expect(source.planKey == nil && source.planCircuitName == nil && source.circuitPlan == nil)
        #expect(source.planWithoutCircuit == old && source.circuitChoice == .inspector)
        #expect(!source.savePlan(Self.plan("Look up"), name: "Make Plan", undo: nil))
        #expect(editor.project.plan == old && editor.undoManager?.canUndo == false)
        // The circuit chosen, the plan there is the circuit's.
        let input = try #require(editor.project.dataInputs.first)
        step([try #require(editor.undoManager)]) {
            editor.updateInput(input.id, name: "Set Circuit") { $0.changeDataSettings { $0.circuitID = key } }
        }
        #expect(source.planKey == key && source.planWithoutCircuit == nil && editor.project.plan == old)
    }

    @Test func aSessionWithNoCircuitSaysWhereToChooseIt() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try entry(at: nil)
        let source = LogbookCoachingSource(entry: entry)
        #expect(source.planKey == nil && source.circuitChoice == .logbook)
        #expect(source.planNeedsCircuit.contains("track day in the Logbook"))
        #expect(!source.savePlan(Self.plan("Brake later"), name: "Make Plan", undo: nil))
        // Chosen there while the window is open on the session, a plan can be made at once.
        entry.circuitID = key
        try AppLogbook.shared.save(entry)
        model.reload()
        #expect(source.planKey == key)
        step([]) { source.savePlan(Self.plan("Brake later"), name: "Make Plan", undo: nil) }
        #expect(source.circuitPlan == kept && kept != nil)
    }

    @Test func aPlanSaysWhatItWasMadeFrom() {
        var plan = Self.plan("Brake later")
        let day = plan.made.formatted(date: .abbreviated, time: .omitted)
        #expect(
            PlanWording.provenance(plan, circuit: "Sonoma Raceway")
                == "Made \(day) from lap 2 against your session best. Kept for Sonoma Raceway.")
        plan.fromLap = nil
        #expect(PlanWording.provenance(plan, circuit: nil) == "Made \(day).")
    }
}
