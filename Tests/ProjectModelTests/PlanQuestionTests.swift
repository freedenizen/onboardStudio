import Foundation
import Testing

@testable import ProjectModel

/// What a video that an earlier version saved asks of the plan in it (#937).
@Suite("The question of an old video's plan")
struct PlanQuestionTests {
    private static func plan(_ texts: String..., made: Double = 1_000) -> NextSessionPlan {
        NextSessionPlan(
            experiments: texts.map { PlannedExperiment(cornerLabel: "4", text: $0) },
            made: Date(timeIntervalSince1970: made))
    }

    private static func project(_ plan: NextSessionPlan?) -> Project {
        var project = Project()
        project.plan = plan
        return project
    }

    @Test func itIsAskedWhereTheCircuitHasNoneOrAnOlderOne() {
        let own = Self.plan("Brake later")
        let project = Self.project(own)
        #expect(project.planQuestion(circuits: nil) == PlanQuestion(plan: own, circuits: nil))
        let older = Self.plan("Look up", made: 999)
        #expect(project.planQuestion(circuits: older) == PlanQuestion(plan: own, circuits: older))
        #expect(project.planQuestion(circuits: Self.plan("Look up", made: 1_001)) == nil)
        #expect(project.planQuestion(circuits: own) == nil, "the circuit has this very plan")
        #expect(
            project.planQuestion(circuits: Self.plan("Brake at the 2 board")) == nil, "its own copy, reworded there")
        // Nothing to try is no plan, on either side.
        #expect(project.planQuestion(circuits: Self.plan(" ", made: 1_001))?.circuits == nil)
        #expect(project.planQuestion(circuits: Self.plan(" ", made: 1_001)) != nil)
        for none in [nil, Self.plan(), Self.plan("", " ")] {
            #expect(Self.project(none).planQuestion(circuits: nil) == nil)
        }
    }

    /// An answer is saved with the video, and an Undo to before it keeps it.
    @Test func theAnswerIsARecord() throws {
        let before = Self.project(Self.plan("Brake later"))
        var now = before
        now.answerPlanQuestion()
        #expect(now.planQuestion(circuits: nil) == nil && now.plan == before.plan)
        // It can still be had from the video, by the same rule, and not while it is to be asked about.
        #expect(now.planLeft(circuits: nil)?.plan == now.plan && before.planLeft(circuits: nil) == nil)
        #expect(now.planLeft(circuits: Self.plan("Look up", made: 999)) != nil)
        #expect(
            now.planLeft(circuits: Self.plan("Look up", made: 1_001)) == nil && now.planLeft(circuits: now.plan) == nil)
        #expect(before.keepingRecords(of: now) == now)
        #expect(try Project.decode(now.encoded()) == now)
    }

    /// A file from before the question has no answer in it, and is asked.
    @Test func anEarlierFileIsAsked() throws {
        var json = try #require(
            try JSONSerialization.jsonObject(with: Self.project(Self.plan("Brake later")).encoded()) as? [String: Any])
        #expect(json.removeValue(forKey: "isPlanAnswered") as? Bool == false)
        let old = try Project.decode(JSONSerialization.data(withJSONObject: json))
        #expect(old.isAskedAboutPlan)
    }
}
