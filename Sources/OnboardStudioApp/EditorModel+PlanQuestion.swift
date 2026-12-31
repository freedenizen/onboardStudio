import Foundation
import ProjectModel

// MARK: - The question a video of an earlier version asks of the plan in it (#937)

extension EditorModel {
    /// What is to be asked now, and of which circuit, by name: nothing before the circuits' plans have been read, nor
    /// while the video's circuit is not known.
    var planQuestion: (question: PlanQuestion, circuit: String)? {
        guard project.isAskedAboutPlan, LogbookModel.shared.hasLoaded else { return nil }
        // The circuit is the one the Coaching window has for the video, which kept the plan there.
        let source = ProjectCoachingSource(editor: self)
        guard let circuit = source.planCircuitName, let question = project.planQuestion(circuits: source.circuitPlan)
        else { return nil }
        return (question, circuit)
    }

    /// The plans are read with the Logbook, which a video can be open without. Called after every compile; for a video
    /// with no plan of its own to ask about nothing is read.
    func readPlansForQuestion() {
        if project.isAskedAboutPlan { LogbookModel.shared.loadIfNeeded() }
    }

    /// Save to the Circuit: a step of the video's Undo and of the Logbook's, as a plan made in Coaching is. When it could
    /// not be kept the status line says why, and it is still asked.
    func savePlanToCircuit(_ question: PlanQuestion) {
        let source = ProjectCoachingSource(editor: self)
        guard let circuit = source.planCircuitName,
            source.savePlan(question.plan, name: PlanWording.undoSave, undo: undoManager)
        else { return }
        recordPlanAnswer()
        statusMessage = PlanWording.saved(for: circuit)
    }

    /// Closing the question leaves the circuit as it is.
    func leavePlanInVideo() {
        recordPlanAnswer()
        statusMessage = PlanWording.left
    }

    /// The project remembers that it was answered, with no step in Undo.
    private func recordPlanAnswer() {
        if document.record({ $0.answerPlanQuestion() }) { markEdited() }
        syncFromDocument()
    }
}

extension PlanWording {
    static func questionTitle(circuit: String) -> String { "This video has a plan for next time at \(circuit)" }

    /// When it was made, what the circuit has, what each answer does, and what the plan says.
    static func words(_ question: PlanQuestion) -> String {
        let answers = "Save it, and Coaching and the circuit’s card in the Logbook have it. Close this to leave it out."
        return (["\(provenance(question.plan, circuit: nil)) \(there(question)) \(answers)"] + lines(question))
            .joined(separator: "\n")
    }

    /// The same of a plan that was left where it is.
    static func leftInVideo(_ question: PlanQuestion) -> String {
        (["The open video has a plan of its own. \(provenance(question.plan, circuit: nil)) \(there(question))"]
            + lines(question)).joined(separator: "\n")
    }

    private static func there(_ question: PlanQuestion) -> String {
        question.circuits.map {
            "The circuit has an older one, made \($0.made.formatted(date: .abbreviated, time: .omitted)), which it "
                + "would replace."
        } ?? "The circuit has none."
    }

    private static func lines(_ question: PlanQuestion) -> [String] {
        question.plan.experiments.filter { !$0.text.isEmpty }.map { "\($0.title): \($0.text)" }
    }

    static func saved(for circuit: String) -> String {
        "Saved the plan for \(circuit). It is in Coaching, and on the circuit’s card in the Logbook."
    }

    static let left = "The plan stays in this video’s file, and you are not asked again."
    static let undoSave = "Save Plan to the Circuit"
    static let saveHelp = "Keep this plan for the circuit, where Coaching and the Logbook show it"
    static let leave = "Leave the Plan in This Video"
    static let leaveHelp = "Leave the circuit as it is, and do not ask again"
}
