import ProjectModel
import SwiftUI
import TelemetryKit

/// Which of its two faces the Coaching window shows (#458).
enum CoachingMode: String, CaseIterable, Identifiable {
    case walkthrough, allCorners
    /// The laps as data (#556): the Analysis view, on Coaching's laps.
    case data

    var id: String { rawValue }

    var title: String {
        switch self {
        case .walkthrough: "Walkthrough"
        case .allCorners: "All Corners"
        case .data: "Data"
        }
    }
}

/// The guided debrief (#458): the lap in a sentence, then its three biggest losses one corner at a
/// time — what happened, what to try, where it was — then the plan made of what the driver chose
/// to try, kept with the circuit.
struct CoachingWalkthroughView<Change: View>: View {
    let analysis: CoachingAnalysis
    let lapNumber: Int
    let units: CoachingUnits
    /// Every other complete lap of the session, for the spread of lines through a corner.
    let others: [LapProfile]
    /// The road at the circuit's real edges, where it has them (#918).
    let road: CoachingRoad?
    let source: any CoachingSource
    /// How far the session's positions can be trusted, as measured; `nil` when not judged (#908).
    var gps: GPSQuality?
    /// The lap, what it is compared with and how the two are lined up, in a popover.
    let change: () -> Change
    /// What Watch plays for a corner (#516).
    let watch: (CornerComparison) async -> WatchFootage
    /// Marks a corner as held up by traffic or a flag (#571); the reading then leaves it out.
    var markTraffic: ((CornerComparison, TrafficSpan.Kind) -> Void)?
    /// Answers the telemetry's traffic suggestion for a corner (#572): traffic, or not.
    var answerSuggestion: ((TrafficSuggestion, Bool) -> Void)?
    /// Whether the lap being read counts, and the way to leave it out (#554).
    var lapMarking: LapMarking?

    @State private var step: CoachingWalkthrough.Step = .lap
    /// The corners the driver means to try next time, by index: all of them to begin with.
    @State private var chosen: Set<Int>
    @State private var draft: NextSessionPlan?
    @State private var showingChange = false
    /// The plan as Save Plan kept it, and the circuit it was kept for, until a note is changed.
    @State private var kept: (plan: NextSessionPlan, circuit: String)?
    /// How many times the words in the notes were saved, for `fieldUndo`: a note being edited keeps its own typing over
    /// the window's steps, and Edit ▸ Undo would take that back before the plan saved after it (#937).
    @State private var saves = 0
    /// That circuit while it has that plan: Edit ▸ Undo takes it away again, and Redo brings it back (#937).
    private var saved: String? { kept.flatMap { $0.plan == source.circuitPlan ? $0.circuit : nil } }
    @Environment(\.undoManager) private var undoManager

    private var walkthrough: CoachingWalkthrough { CoachingWalkthrough(analysis: analysis) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Group {
                    switch step {
                    case .lap: lapStep
                    case .corner(let index):
                        if let opportunity = analysis.top.first(where: { $0.corner.index == index }) {
                            cornerStep(opportunity)
                        }
                    case .plan: planStep
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            navigation
        }
    }

    // MARK: - The lap

    private var lapStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lap \(lapNumber)").font(.largeTitle.weight(.semibold))
            Text(analysis.headline(lapNumber: lapNumber, units: units))
                .font(.title3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("coaching.walkthrough.headline")
            let detail = [analysis.splicedFrom, analysis.alignmentLine].compactMap { $0 }.joined(separator: ". ")
            if !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button("Change…") { showingChange = true }
                .popover(isPresented: $showingChange, arrowEdge: .bottom) { change() }
                .help("Choose the lap, what it is compared with, and how the two are lined up")
                .accessibilityIdentifier("coaching.walkthrough.change")
            // Before the corners, what the Logbook says when the positions cannot place them (#908).
            CornerAdviceCaution(measured: gps, units: units)
            if analysis.top.isEmpty {
                Text("Nothing was lost against \(analysis.referencePhrase), so there is no corner to go through.")
                    .foregroundStyle(.secondary)
            } else {
                Text(
                    analysis.top.count == 1
                        ? "One corner to go through:"
                        : "\(analysis.top.count) corners to go through, biggest loss first:"
                )
                .font(.headline)
                .padding(.top, 6)
                ForEach(analysis.top) { opportunity in
                    Label(opportunity.note.headline, systemImage: "\(opportunity.rank).circle")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            LeftOutCorners(analysis: analysis, source: source)
            LapTrafficNotes(analysis: analysis, lapNumber: lapNumber, marking: lapMarking)
        }
    }

    // MARK: - A corner

    private func cornerStep(_ opportunity: Opportunity) -> some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                Text(opportunity.note.headline)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.walkthrough.corner")
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(opportunity.note.evidence, id: \.self) { line in
                        Label(line, systemImage: "circle.fill")
                            .labelStyle(EvidenceLabelStyle())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("What to try").font(.headline).padding(.top, 4)
                // In full: cut to a line on a card, it was the part that could not be read (#458).
                Text(opportunity.note.suggestion)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.walkthrough.suggestion")
                // One name for it everywhere: the Plan for Next Time, made of things to try (#671).
                Toggle("Add to the plan for next time", isOn: tryBinding(opportunity.corner.index))
                    .accessibilityIdentifier("coaching.walkthrough.try")
                CornerTrafficControls(
                    corner: opportunity.corner, units: units, hasClip: source.hasClip, markTraffic: markTraffic,
                    answerSuggestion: answerSuggestion)
            }
            .frame(minWidth: 280, maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 16) {
                CornerWatchView(entry: (source as? LogbookCoachingSource)?.entry) { await watch(opportunity.corner) }
                    .id([opportunity.corner.index, source.editor?.preview.compiled == nil ? 0 : 1])
                CornerLinesView(
                    analysis: analysis, comparison: opportunity.corner, units: units, others: others, road: road)
                CornerSpeedChart(analysis: analysis, comparison: opportunity.corner, units: units, others: others)
                PhaseLossBars(comparison: opportunity.corner, units: units)
            }
            .frame(width: 320)
        }
    }

    private func tryBinding(_ corner: Int) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(corner) },
            set: { isOn in
                if isOn { chosen.insert(corner) } else { chosen.remove(corner) }
            })
    }

    // MARK: - The plan

    private var planStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Plan for Next Time").font(.largeTitle.weight(.semibold))
            Text(keptWhere).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let draft, !draft.experiments.isEmpty {
                ForEach(Array(draft.experiments.enumerated()), id: \.element.id) { index, experiment in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(experiment.title).font(.headline)
                        TextField(experiment.title, text: experimentText(index), axis: .vertical)
                            .lineLimit(2...6)
                            .fieldUndo(taken: saves)
                            // The title is only the hint inside the field, and the draft hides it (#1030).
                            .accessibilityLabel(experiment.title)
                            .accessibilityIdentifier("coaching.walkthrough.experiment.\(index)")
                    }
                }
            } else {
                Text("Nothing to try has been chosen. Go back to a corner and turn on Add to the plan for next time.")
                    .foregroundStyle(.secondary)
            }
            if let previous = source.circuitPlan ?? source.planWithoutCircuit, Self.said(previous) != Self.said(draft) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(PlanWording.heading(previous)).font(.headline)
                        .accessibilityIdentifier("coaching.walkthrough.previous")
                    if canSave {
                        Text("Save Plan puts the new plan in its place.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(previous.experiments) { experiment in
                        Text("\(experiment.title): \(experiment.text)")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 6)
            }
            if let saved {
                Label("Saved for \(saved).", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coaching.walkthrough.saved")
                // The walk is over (#760): it said nothing, and still offered Back and Save Plan.
                Text(Self.walkIsOver(savedFor: saved))
                    .accessibilityIdentifier("coaching.walkthrough.over")
            }
        }
    }

    /// Where the plan will be kept, in a sentence.
    private var keptWhere: String {
        if let circuit = source.planCircuitName {
            return "Kept for \(circuit): it is there when you prepare to go back, and on the Season page."
        }
        return source.planNeedsCircuit
    }

    private var canSave: Bool {
        guard let draft, !draft.experiments.isEmpty else { return false }
        return source.planKey != nil
    }

    /// The plan from the corners chosen, in the order they were gone through; text already edited
    /// for a corner is kept when the driver goes back and comes here again.
    private func makeDraft() {
        let edited = Dictionary(
            (draft?.experiments ?? []).map { ($0.cornerLabel, $0.text) }, uniquingKeysWith: { first, _ in first })
        var plan = NextSessionPlan.chosen(
            analysis.top.filter { chosen.contains($0.corner.index) }, from: analysis, lapNumber: lapNumber)
        for index in plan.experiments.indices {
            if let text = edited[plan.experiments[index].cornerLabel] { plan.experiments[index].text = text }
        }
        // A plan chosen differently on the way round again is not the one saved.
        guard Self.said(plan) != Self.said(draft) else { return }
        kept = nil
        draft = plan
    }

    /// What a plan says to try and where, as it would be saved.
    private static func said(_ plan: NextSessionPlan?) -> [String] {
        plan?.experiments.map { "\($0.cornerLabel)\n\(trimmed($0.text))" } ?? []
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func experimentText(_ index: Int) -> Binding<String> {
        Binding(
            get: { draft?.experiments.indices.contains(index) == true ? draft?.experiments[index].text ?? "" : "" },
            set: { text in
                guard let experiments = draft?.experiments, experiments.indices.contains(index) else { return }
                let old = experiments[index].text
                // A click into a note sets it unchanged: only new words make the plan unsaved (#760).
                if Self.trimmed(text) != Self.trimmed(old) { kept = nil }
                draft?.experiments[index].text = text
            })
    }

    private func save() {
        guard var plan = draft else { return }
        plan.experiments = plan.experiments.map { experiment in
            var trimmed = experiment
            trimmed.text = Self.trimmed(experiment.text)
            return trimmed
        }
        guard source.savePlan(plan, name: "Make Plan", undo: undoManager) else { return }
        kept = source.planCircuitName.map { (plan, $0) }
        saves += 1
    }

    // MARK: - Moving through

    private var navigation: some View {
        HStack {
            Button("Back") { go(walkthrough.previous(before: step)) }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(walkthrough.previous(before: step) == nil)
                .help("The step before (⌘[)")
                .accessibilityIdentifier("coaching.walkthrough.back")
            Spacer()
            Text(stepTitle)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("coaching.walkthrough.step")
            Spacer()
            if step == .plan, saved != nil {
                // Saved and unchanged: the walk is over, and the way on is round again (#760).
                Button("Start Over") { go(.lap) }
                    .keyboardShortcut(.defaultAction)
                    .help("Back to the lap, to go through its corners again")
                    .accessibilityIdentifier("coaching.walkthrough.startOver")
            } else if step == .plan {
                Button("Save Plan", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
                    .accessibilityIdentifier("coaching.walkthrough.savePlan")
            } else {
                Button("Next") { go(walkthrough.next(after: step)) }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("coaching.walkthrough.next")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

// Outside the type's body, which is long enough with the steps in it.
extension CoachingWalkthroughView {
    init(
        analysis: CoachingAnalysis, lapNumber: Int, units: CoachingUnits, others: [LapProfile], road: CoachingRoad?,
        source: any CoachingSource, gps: GPSQuality? = nil, watch: @escaping (CornerComparison) async -> WatchFootage,
        markTraffic: ((CornerComparison, TrafficSpan.Kind) -> Void)? = nil,
        answerSuggestion: ((TrafficSuggestion, Bool) -> Void)? = nil,
        lapMarking: LapMarking? = nil,
        @ViewBuilder change: @escaping () -> Change
    ) {
        self.markTraffic = markTraffic
        self.answerSuggestion = answerSuggestion
        self.lapMarking = lapMarking
        self.analysis = analysis
        self.lapNumber = lapNumber
        self.units = units
        self.others = others
        self.road = road
        self.source = source
        self.gps = gps
        self.change = change
        self.watch = watch
        _chosen = State(initialValue: Set(analysis.top.map(\.corner.index)))
    }
}

extension CoachingWalkthroughView {
    private var stepTitle: String {
        switch step {
        case .lap: return "The Lap"
        case .corner(let index):
            let label = analysis.top.first { $0.corner.index == index }?.corner.label ?? "\(index)"
            guard let position = walkthrough.position(of: step) else { return "Turn \(label)" }
            return "Turn \(label) · \(position.number) of \(position.count)"
        case .plan: return "Plan for Next Time"
        }
    }

    private func go(_ destination: CoachingWalkthrough.Step?) {
        guard let destination else { return }
        if destination == .plan { makeDraft() }
        step = destination
    }

    /// What follows a saved plan, in a sentence: where it is now and where to look closer.
    static func walkIsOver(savedFor circuit: String) -> String {
        "That is the end of the walk: the plan is on \(circuit)'s card in the Logbook when you prepare to go "
            + "back. To look closer at the laps, choose Data in the toolbar."
    }
}
