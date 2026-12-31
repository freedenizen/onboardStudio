import ProjectModel
import SwiftUI
import TelemetryKit

/// The Plan for Next Time section of the Coaching window (#330): the circuit's plan, editable, whichever session it was
/// made from, with a video of this one or without (#937).
struct NextSessionPlanView: View {
    let source: any CoachingSource
    let analysis: CoachingAnalysis?
    let lapNumber: Int
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Plan for Next Time").font(.subheadline.weight(.semibold))
            if source.planKey == nil {
                needsCircuit
            } else if let plan = source.circuitPlan {
                experiments(plan)
            } else {
                note(
                    "Three things to try next time, written from the opportunities and kept for "
                        + "\(source.planCircuitName ?? "the circuit")."
                )
                makeButton("Make a Plan").accessibilityIdentifier("coaching.makePlan")
            }
            PlanLeftInVideo(source: source)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coaching.plan")
    }

    /// Nothing to keep a plan for: what to do about it, and what a video from before had planned.
    @ViewBuilder private var needsCircuit: some View {
        note(source.planNeedsCircuit).accessibilityIdentifier("coaching.plan.needsCircuit")
        if let old = source.planWithoutCircuit {
            ForEach(old.experiments) { experiment in
                Text("\(experiment.title): \(experiment.text)")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.plan.old")
            }
            Text(PlanWording.provenance(old, circuit: nil)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func note(_ words: String) -> some View {
        Text(words)
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func makeButton(_ title: String) -> some View {
        Button(title) {
            guard let analysis else { return }
            source.savePlan(
                .suggested(from: analysis, lapNumber: lapNumber), name: "Make Plan", undo: undoManager)
        }
        .disabled(analysis?.opportunities.isEmpty != false)
    }

    private func experiments(_ plan: NextSessionPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(plan.experiments.enumerated()), id: \.element.id) { index, experiment in
                ExperimentRow(experiment: experiment, number: index + 1) { text in
                    change("Edit Plan") { $0.wording(experiment.id, as: text) }
                } remove: {
                    change("Remove from Plan") { $0.removing(experiment.id) }
                }
            }
            HStack {
                Button("Add to Plan") { change("Add to Plan") { $0.addingLine() } }
                    .accessibilityIdentifier("coaching.plan.add")
                if analysis?.opportunities.isEmpty == false {
                    makeButton("Start Over")
                        .help("Put a plan made from the opportunities above in place of this one")
                        .accessibilityIdentifier("coaching.plan.startOver")
                }
                Spacer()
                Text(PlanWording.provenance(plan, circuit: source.planCircuitName))
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("coaching.plan.provenance")
            }
        }
    }

    /// Of the plan as it is when it is changed: a field gives its words up after another change was made.
    private func change(_ name: String, _ change: (NextSessionPlan) -> NextSessionPlan) {
        guard let plan = source.circuitPlan else { return }
        source.savePlan(change(plan), name: name, undo: undoManager)
    }
}

/// One experiment: its corner and an editable line, committed on Return or when focus leaves.
struct ExperimentRow: View {
    let experiment: PlannedExperiment
    let number: Int
    let commit: (String) -> Void
    let remove: () -> Void
    @State private var text = ""
    /// How many times the field took words nobody typed in it, for `fieldUndo`.
    @State private var taken = 0
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(experiment.title).font(.callout.weight(.semibold)).frame(width: 64, alignment: .leading)
            TextField("What to try", text: $text, axis: .vertical)
                .lineLimit(1...4)
                // As tall as its words: above the Logbook's table the field was held to one line
                // and each thing to try was cut off mid-sentence (#671).
                .fixedSize(horizontal: false, vertical: true)
                .focused($focused)
                .onReturn { commit(text) }
                .fieldUndo(taken: taken)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit(text) } }
                .accessibilityLabel("Thing to Try \(number)")
                .accessibilityIdentifier("coaching.plan.experiment.\(number)")
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove Thing to Try \(number)")
                .accessibilityIdentifier("coaching.plan.remove.\(number)")
                .help("Remove this from the plan")
        }
        .onAppear { text = experiment.text }
        // The model is the truth: an undo while the field is focused must show too.
        .onChange(of: experiment.text) { _, new in
            text = new
            taken += 1
        }
    }
}
