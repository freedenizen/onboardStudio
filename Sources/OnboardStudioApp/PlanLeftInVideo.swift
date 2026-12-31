import ProjectModel
import SwiftUI

/// The way back to a plan that stayed in a video an earlier version saved (#937): its question was closed, or what it
/// saved was taken back. Under the circuit's plan in Coaching, for as long as that is older or there is none.
struct PlanLeftInVideo: View {
    let source: any CoachingSource
    @Environment(\.undoManager) private var undoManager

    private var left: PlanQuestion? {
        guard source.planKey != nil, LogbookModel.shared.hasLoaded else { return nil }
        return source.editor?.project.planLeft(circuits: source.circuitPlan)
    }

    var body: some View {
        if let left {
            VStack(alignment: .leading, spacing: 4) {
                Text(PlanWording.leftInVideo(left))
                    // The corner table is under it: the whole of a long plan is in the help tag.
                    .lineLimit(5)
                    .help(PlanWording.leftInVideo(left))
                    .accessibilityIdentifier("coaching.plan.inVideo")
                Button("Save to the Circuit") {
                    source.savePlan(left.plan, name: PlanWording.undoSave, undo: undoManager)
                }
                .help(PlanWording.saveHelp)
                .accessibilityIdentifier("coaching.plan.inVideo.save")
            }
            .font(.callout).foregroundStyle(.secondary)
            .padding(.top, 4)
        }
    }
}
