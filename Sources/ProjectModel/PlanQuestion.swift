import Foundation

/// What a video that an earlier version saved asks of the plan in it, once (#937): the plan for next time was the video's
/// then and is the circuit's now, and this one is not with the circuit.
public struct PlanQuestion: Hashable, Sendable {
    /// The video's own, which stays in its file whatever is answered.
    public let plan: NextSessionPlan
    /// The circuit's, made before the video's; `nil` where it has none.
    public let circuits: NextSessionPlan?
}

extension NextSessionPlan {
    /// Whether it has nothing to try: no line, or none with words in it.
    var isBlank: Bool { experiments.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
}

extension Project {
    /// Whether the question can be due, which asks nothing of the circuit.
    public var isAskedAboutPlan: Bool { !isPlanAnswered && plan.map { !$0.isBlank } ?? false }

    /// The question that is due, beside the plan the circuit has now; `nil` when none is. A plan made since the video's,
    /// or that is the video's, is the one to keep: the driver is past this one.
    public func planQuestion(circuits: NextSessionPlan?) -> PlanQuestion? {
        isAskedAboutPlan ? ownPlan(circuits: circuits) : nil
    }

    /// The same once it was answered: the video was closed to it, or what was saved was taken back.
    public func planLeft(circuits: NextSessionPlan?) -> PlanQuestion? {
        isPlanAnswered ? ownPlan(circuits: circuits) : nil
    }

    private func ownPlan(circuits: NextSessionPlan?) -> PlanQuestion? {
        guard let plan, !plan.isBlank else { return nil }
        let circuits = circuits.flatMap { $0.isBlank ? nil : $0 }
        if let circuits, circuits.made >= plan.made { return nil }
        return PlanQuestion(plan: plan, circuits: circuits)
    }

    /// The driver answered, or closed the question. A record of that, which Undo does not take back
    /// (`keepingRecords(of:)`).
    public mutating func answerPlanQuestion() { isPlanAnswered = true }
}
