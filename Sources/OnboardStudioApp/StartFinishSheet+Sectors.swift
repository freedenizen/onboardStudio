import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - The circuit's sectors, in the sheet (#934)

extension StartFinishSheet {
    /// How the circuit divides a lap, whatever times this session.
    @ViewBuilder func sectorsSection(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        Section {
            if editor.canChangeSectors {
                Picker(selection: division(editor, trace)) {
                    ForEach(SectorSpec.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Sectors")
                    Text(editor.movedConfiguration.map { "\($0)'s" } ?? "The circuit's")
                }
                .help("What divides a lap here, for every session at the circuit")
                .accessibilityIdentifier("startFinish.sectorMode")
                if editor.sectors.mode == .manual {
                    gateRows(editor)
                } else {
                    Stepper(
                        "Number of sectors: \(editor.sectors.count)",
                        value: Binding(get: { editor.sectors.count }, set: { editor.setSectorCount($0) }),
                        in: StartFinishEditor.sectorCounts
                    )
                    .accessibilityIdentifier("startFinish.sectorCount")
                }
            } else {
                LabeledContent("Sectors") {
                    Text(editor.sectors.words).accessibilityIdentifier("startFinish.sectors")
                }
                .help("The app does not know this circuit, so it keeps no sectors for it")
            }
        }
    }

    /// Gates begin where the sectors do now, to be moved from there.
    private func division(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> Binding<SectorSpec.Mode> {
        Binding(
            get: { editor.sectors.mode },
            set: { mode in
                editor.divide(by: mode, proposed: (preview?.sectorTimes ?? []).compactMap(trace.line(at:)))
            })
    }

    @ViewBuilder private func gateRows(_ editor: StartFinishEditor) -> some View {
        let order = GateOrder(editor.gates, preview: preview)
        ForEach(Array(order.indices.enumerated()), id: \.element) { place, index in
            LabeledContent {
                HStack {
                    Text(gateWords(order.times[index])).foregroundStyle(.secondary).monospacedDigit()
                        .accessibilityIdentifier("startFinish.gateTime.\(place + 1)")
                    Button("Remove") { editor.removeGate(at: index) }
                        .accessibilityLabel("Remove Gate \(place + 1)")
                        .accessibilityIdentifier("startFinish.removeGate.\(place + 1)")
                }
            } label: {
                Text("Gate \(place + 1)")
            }
        }
        if editor.gates.isEmpty {
            note(
                "With no gate a lap is not divided. "
                    + (editor.clickAddsGate ? "Click the track to add one." : "Add Gate Here puts one at the dot."))
        }
    }

    /// How far into the best lap a gate is, or that it divides nothing.
    private func gateWords(_ time: Double?) -> String {
        guard isCounted, let best = preview?.bestLap else { return "" }
        return time.map { TimeParsing.lapTimeString(max(0, $0 - best.lowerBound)) } ?? "Not crossed"
    }

    func addGateButton(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        Button("Add Gate Here") { editor.addGate(at: position, on: trace, preview: preview) }
            .disabled(!editor.canAddGate)
            .help("Puts a gate at the dot, across the way the car was going")
            .accessibilityIdentifier("startFinish.addGate")
    }

    // MARK: - Said before Done

    /// What the circuit's other sectors do to a session that keeps its laps.
    func splitWords(laps: TimedLaps) -> String {
        guard !laps.isEmpty else { return "This session has no whole laps to split." }
        guard let preview, isCounted else { return "Splitting the laps…" }
        // With nothing on the map that times them, what they are split into is not known before they are read.
        guard preview.bestLap != nil else { return "This session's laps stay as they are." }
        return "This session's laps stay as they are, \(splitInto(preview))."
    }

    /// "split into 4 sectors", as many as the best lap has: a gate it does not cross divides nothing.
    func splitInto(_ preview: TimingPreview) -> String {
        let count = preview.sectorTimes.count + 1
        return count == 1 ? "not split into sectors" : "split into \(count) sectors"
    }
}

/// The gates in the order the best lap comes to them, which is how they are numbered; those it does not cross last.
struct GateOrder {
    /// Their places in the editor's `gates`.
    let indices: [Int]
    /// When the best lap comes to each, by its place in `gates`.
    let times: [Double?]

    init(_ gates: [LapLineSpec], preview: TimingPreview?) {
        // Those worked out before a gate was added or removed are of others.
        let known = preview?.gateTimes ?? []
        let times = known.count == gates.count ? known : gates.map { _ in nil }
        self.times = times
        indices = gates.indices.sorted { (times[$0] ?? .infinity, $0) < (times[$1] ?? .infinity, $1) }
    }

    /// What the gate at `index` of the editor's `gates` is called.
    func number(of index: Int) -> Int { (indices.firstIndex(of: index) ?? index) + 1 }
}

extension StartFinishEditor {
    /// Puts a gate across the track at `time` of the drive, in its place among the others.
    func addGate(at time: Double, on trace: StartFinishTrace, preview: TimingPreview?) {
        guard let gate = trace.line(at: time) else { return }
        let order = GateOrder(gates, preview: preview)
        let into = preview?.bestLap.flatMap { trace.time(nearest: gate, in: $0) } ?? time
        addGate(gate, at: gates.indices.first { (order.times[$0] ?? -.infinity) > into } ?? gates.count)
    }

    /// Has the arrow keys move the next of the line and the gates, in the order the car comes to them.
    func selectNext(_ order: GateOrder) {
        let all = (line == nil ? [] : [Selection.line]) + order.indices.map(Selection.gate)
        guard !all.isEmpty else { return }
        let now = all.firstIndex(of: selected).map { ($0 + 1) % all.count } ?? 0
        selected = all[now]
    }
}
