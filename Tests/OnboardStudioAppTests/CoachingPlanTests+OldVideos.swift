import Foundation
import ProjectModel
import Testing

@testable import OnboardStudioApp

// MARK: - What an old video asks (#937)

extension CoachingPlanTests {
    private static func planned(_ text: String, made day: Double) -> NextSessionPlan {
        NextSessionPlan(
            experiments: [PlannedExperiment(cornerLabel: "4", text: text)],
            made: Date(timeIntervalSince1970: day * 86_400))
    }

    /// The plan of an old video goes to a circuit with none. Undo takes it back, and does not ask again; the answer is
    /// the one thing the video has to save.
    @Test func anOldVideosPlanIsSavedToTheCircuit() async throws {
        defer { leaveNothing() }
        let old = Self.planned("Brake later", made: 20_000)
        let editor = try await video(laps, plan: old)
        let undo = try #require(editor.undoManager)
        // Opening it reads the Logbook, where nothing has yet, as this test on its own shows.
        for _ in 0..<100 where editor.planQuestion == nil { try await Task.sleep(for: .milliseconds(20)) }
        let asked = try #require(editor.planQuestion)
        #expect(asked.question.plan == old && asked.question.circuits == nil)
        #expect(asked.circuit == model.planTitle(key))
        with(logbook: nil) { editor.savePlanToCircuit(asked.question) }
        #expect(kept == old && editor.planQuestion == nil && editor.project.isPlanAnswered)
        #expect(editor.project.plan == old && undo.undoMenuItemTitle == "Undo Save Plan to the Circuit")
        #expect(editor.statusMessage == PlanWording.saved(for: asked.circuit))
        undo.undo()
        editor.syncFromDocument()
        #expect(kept == nil && editor.project.isPlanAnswered && editor.planQuestion == nil, "Undo asks again")
        undo.redo()
        #expect(kept == old)
        #expect(try Project.decode(editor.document.project.encoded()).isPlanAnswered, "it is asked at every opening")
    }

    /// It is asked beside an older plan of the circuit, which it replaces and Undo brings back, and not beside one made
    /// since, or its own copy there.
    @Test func onlyAnOlderPlanOfTheCircuitIsReplaced() async throws {
        defer { leaveNothing() }
        let old = Self.planned("Brake later", made: 20_000)
        let editor = try await video(laps, plan: old)
        model.loadIfNeeded()
        let circuits = manager()
        for (made, isAsked) in [(20_001.0, false), (20_000, false), (19_999, true)] {
            try save(Self.planned("Look up", made: made), undo: circuits)
            #expect((editor.planQuestion != nil) == isAsked, "made on day \(made)")
        }
        let asked = try #require(editor.planQuestion)
        let older = try #require(asked.question.circuits)
        #expect(PlanWording.words(asked.question).contains("older one"))
        with(logbook: nil) { editor.savePlanToCircuit(asked.question) }
        #expect(kept == old && !circuits.canUndo)
        editor.undoManager?.undo()
        #expect(kept == older)
    }

    /// Closed, it is remembered with no step for it, and the circuit is as it was.
    @Test func aPlanLeftInTheVideoIsNotAskedAboutAgain() async throws {
        defer { leaveNothing() }
        let old = Self.planned("Brake later", made: 20_000)
        let editor = try await video(laps, plan: old)
        model.loadIfNeeded()
        try #require(editor.planQuestion != nil)
        editor.leavePlanInVideo()
        #expect(editor.planQuestion == nil && kept == nil && editor.undoManager?.canUndo == false)
        let saved = try Project.decode(editor.document.project.encoded())
        #expect(saved.plan == old && !saved.isAskedAboutPlan)

        // Coaching has the way back to it, until the circuit has it, and again once that is taken back (#937).
        let source = ProjectCoachingSource(editor: editor)
        @MainActor func left() -> PlanQuestion? { editor.project.planLeft(circuits: source.circuitPlan) }
        let question = try #require(left())
        #expect(PlanWording.leftInVideo(question).contains("Turn 4: Brake later"))
        let undo = manager()
        with(logbook: nil) { source.savePlan(question.plan, name: PlanWording.undoSave, undo: undo) }
        #expect(kept == old && left() == nil)
        editor.undoManager?.undo()
        #expect(kept == nil && left() == question)
    }

    /// The question waits for a circuit to ask about. A video with nothing planned has none.
    @Test func withoutACircuitOrAPlanNothingIsAsked() async throws {
        defer { leaveNothing() }
        model.loadIfNeeded()
        let editor = try await video(
            Self.fixture("coaching-laps.csv"), plan: Self.planned("Brake later", made: 20_000))
        #expect(editor.planQuestion == nil && !editor.project.isPlanAnswered)
        let input = try #require(editor.project.dataInputs.first)
        group(try #require(editor.undoManager)) {
            editor.updateInput(input.id, name: "Set Circuit") { $0.changeDataSettings { $0.circuitID = key } }
        }
        #expect(editor.planQuestion != nil)
        let blank = try await video(laps)
        #expect(blank.planQuestion == nil)
    }

    /// The bar says when the plan was made, what the circuit has and what the plan says.
    @Test func theQuestionSaysWhatThePlanIs() throws {
        defer { leaveNothing() }
        var project = Project()
        project.plan = Self.plan("Brake later", "Look up")
        let question = try #require(project.planQuestion(circuits: nil))
        #expect(PlanWording.questionTitle(circuit: "Sonoma") == "This video has a plan for next time at Sonoma")
        let words = PlanWording.words(question)
        #expect(words.hasSuffix("\nTurn 4: Brake later\nTurn 4: Look up") && words.contains("The circuit has none."))
        #expect(words.contains("from lap 2 against your session best"))
    }
}
