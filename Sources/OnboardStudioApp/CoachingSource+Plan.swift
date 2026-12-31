import Foundation
import ProjectModel
import TelemetryKit

/// Where a plan made in the Coaching window is kept (#458, #937): with the circuit alone, from a video or a logbook
/// session alike, so there is one of it, there when the driver prepares to go back (#460) and on the Season page.
extension CoachingSource {
    /// The circuit a plan is kept for: its name, `nil` when there is none to keep it for (#458).
    var planCircuitName: String? { planKey.flatMap(LogbookModel.shared.planTitle) }

    /// What there is to try at the circuit next time, made from this session or from one before it.
    var circuitPlan: NextSessionPlan? {
        planKey.flatMap { LogbookModel.shared.plans[$0] }.flatMap { $0.experiments.isEmpty ? nil : $0 }
    }

    /// A plan of the video's own, from before a plan was the circuit's, while there is no circuit to have it.
    var planWithoutCircuit: NextSessionPlan? {
        guard planKey == nil, let plan = editor?.project.plan, !plan.experiments.isEmpty else { return nil }
        return plan
    }

    /// Keeps `plan` for the circuit, and none of it takes the plan away; `false` when it could not be. A step of the
    /// window's Undo, and of the Logbook's (#543).
    @discardableResult
    func savePlan(_ plan: NextSessionPlan?, name: String, undo: UndoManager?) -> Bool {
        guard let planKey else { return false }
        do {
            // The Coaching window's Undo is its video's, where that keeps the choices.
            try LogbookModel.shared.savePlan(plan, for: planKey, name: name, undo: ownVideo?.undoManager ?? undo)
            return true
        } catch {
            let circuit = planCircuitName ?? "the circuit"
            message = "The plan could not be kept for \(circuit): \(error.localizedDescription)"
            return false
        }
    }

    /// Why a plan cannot be kept, and what to do about it.
    var planNeedsCircuit: String { PlanWording.needsCircuit(chosenIn: circuitChoice) }
}

/// Where a session's circuit is chosen, for a plan to be kept.
enum PlanCircuitChoice {
    case logbook, inspector
    /// Not at all: a course set out for the day is no circuit to go back to.
    case course
}

enum PlanWording {
    /// What the circuit's plan is called beside a new one. One made today is not from last time: it was saved before a
    /// note, the corners or the lap was changed.
    static func heading(_ plan: NextSessionPlan, now: Date = Date(), calendar: Calendar = .current) -> String {
        calendar.isDate(plan.made, inSameDayAs: now) ? "Saved plan" : "Planned last time"
    }

    static func needsCircuit(chosenIn place: PlanCircuitChoice) -> String {
        switch place {
        case .logbook:
            "A plan is kept for a circuit, and the Logbook does not know this session's. Choose the circuit for its "
                + "track day in the Logbook first."
        case .inspector:
            "A plan is kept for a circuit, and this data file's is not known. Choose it first, under Track in the "
                + "file's inspector."
        case .course:
            "A plan is kept for a circuit, to go back to. This session was driven on a course set out for the day."
        }
    }

    /// "Made 12 Oct 2026 from lap 5 against your session best. Kept for Sonoma Raceway."
    static func provenance(_ plan: NextSessionPlan, circuit: String?) -> String {
        var made = "Made \(plan.made.formatted(date: .abbreviated, time: .omitted))"
        if let lap = plan.fromLap, let phrase = plan.referencePhrase { made += " from lap \(lap) against \(phrase)" }
        return made + "." + (circuit.map { " Kept for \($0)." } ?? "")
    }
}

extension ProjectCoachingSource {
    /// The circuit of the session in the Logbook, else the one the video has for its file.
    var planKey: String? {
        guard let input, let editor else { return nil }
        if let entry = logbookEntry {
            let key = LogbookFilter.circuitKey(of: entry)
            if LogbookModel.canPlan(key) { return key }
            if entry.course != nil { return nil }
        }
        return editor.trackKey(for: input.id)
    }

    var circuitChoice: PlanCircuitChoice {
        if logbookEntry?.course != nil { return .course }
        guard let input, let editor else { return .inspector }
        return editor.circuitRights(of: input.id).canSetHere ? .inspector : .logbook
    }
}

extension LogbookCoachingSource {
    /// As the Logbook has it now: its circuit may have been chosen since the window opened on it.
    private var entryNow: LogbookEntry { LogbookModel.shared.entry(id: entry.id) ?? entry }

    /// The circuit and the configuration the session drove: each configuration keeps its own plan (#549).
    var planKey: String? {
        let key = LogbookFilter.circuitKey(of: entryNow)
        return LogbookModel.canPlan(key) ? key : nil
    }

    var circuitChoice: PlanCircuitChoice { entryNow.course == nil ? .logbook : .course }
}
