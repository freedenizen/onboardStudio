import Charts
import ProjectModel
import SwiftUI
import TelemetryKit

/// One corner, read closely (#322): the time lost in each phase, both laps' readings side by
/// side with where each came from, the two lines through the corner, and the way to the video.
struct CornerDetailView: View {
    let analysis: CoachingAnalysis
    let comparison: CornerComparison
    let units: CoachingUnits
    /// Every other complete lap of the session, for the spread of lines through the corner (#334).
    var others: [LapProfile] = []
    /// The road at the circuit's real edges, where it has them (#918).
    var road: CoachingRoad?
    /// `nil` when the reference cannot be filmed: a spliced lap, or a file without a camera.
    let compareInVideo: (() -> Void)?
    /// Makes a video of the session, while none is open on it (#937).
    var makeVideo: (() -> Void)?
    /// The lap being read, for the traffic mark's label.
    var lapNumber: Int?
    /// Whose video may have marks of its own, which is said under the corner's.
    var source: (any CoachingSource)?
    /// Marks the corner as held up by traffic or a flag, or clears it (#571).
    var markTraffic: ((TrafficSpan.Kind?) -> Void)?
    /// Answers the telemetry's traffic suggestion for the corner (#572).
    var answerSuggestion: ((TrafficSuggestion, Bool) -> Void)?

    private var format: CoachingNotes.Formatter { CoachingNotes.Formatter(units: units) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Compare in Video by the corner's name: below the readings it was out of sight (#458).
                HStack(alignment: .firstTextBaseline) {
                    Text("Turn \(comparison.label)").font(.title3.weight(.semibold))
                    Spacer()
                    if let compareInVideo {
                        Button("Compare in Video", action: compareInVideo)
                            .help("Lay the video out with both laps' pictures over this corner")
                            .accessibilityIdentifier("coaching.compareInVideo")
                    } else if let makeVideo {
                        Button("Make a Video", action: makeVideo)
                            .help(
                                "Make a video from this session, with its data, its clips and the last layout used, to "
                                    + "see the corner in its picture"
                            )
                            .accessibilityIdentifier("coaching.makeProject")
                    }
                }
                if let video = source?.videoWithoutClip { NoClipNote(add: video.addVideo) }
                if let markTraffic, let lapNumber {
                    CornerMarkPicker(
                        comparison: comparison, referencePhrase: analysis.referencePhrase, lapNumber: lapNumber,
                        mark: markTraffic)
                    if let source { AnyView(source.ownTrafficNote) }
                }
                if let suggestion = comparison.suggestion, let answerSuggestion {
                    TrafficSuggestionNote(suggestion: suggestion, units: units, hasClip: source?.hasClip ?? false) {
                        answerSuggestion(suggestion, $0)
                    }
                }
                PhaseLossBars(comparison: comparison, units: units)
                CornerLinesView(
                    analysis: analysis, comparison: comparison, units: units, others: others, road: road)
                readings
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("coaching.detail")
    }

    /// Both laps' readings, one row per measurement.
    private var readings: some View {
        let lap = comparison.lap
        let reference = comparison.reference
        return VStack(alignment: .leading, spacing: 4) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    Text("This lap").font(.caption.weight(.semibold)).gridColumnAlignment(.trailing)
                    Text(analysis.reference.label).font(.caption.weight(.semibold)).gridColumnAlignment(.trailing)
                }
                row("Brake point", before(lap.brakePointMeters), before(reference.brakePointMeters))
                row("Peak braking", lap.peakBrakingG.map(format.g), reference.peakBrakingG.map(format.g))
                row("Brakes off", relative(lap.brakeReleaseMeters), relative(reference.brakeReleaseMeters))
                row(
                    "Trail braking", lap.trailBrakingMeters.map(format.metres),
                    reference.trailBrakingMeters.map(format.metres))
                row("Entry speed", format.speed(lap.entrySpeed), format.speed(reference.entrySpeed))
                row("Minimum speed", format.speed(lap.minimumSpeed), format.speed(reference.minimumSpeed))
                row("Slowest point", relative(lap.minimumSpeedMeters), relative(reference.minimumSpeedMeters))
                row("Throttle", relative(lap.throttlePickupMeters), relative(reference.throttlePickupMeters))
                row("Full throttle", relative(lap.fullThrottleMeters), relative(reference.fullThrottleMeters))
                row("Exit speed", format.speed(lap.exitSpeed), format.speed(reference.exitSpeed))
                row("Coasting", lap.coastingSeconds.map(format.seconds), reference.coastingSeconds.map(format.seconds))
                row("Peak lateral G", lap.peakLateralG.map(format.g), reference.peakLateralG.map(format.g))
                // How much of the car's grip, and how far it fell between braking and turning (#558).
                row(
                    "Grip used", comparison.lapGrip.map(Self.gripUsed),
                    comparison.referenceGrip.map(Self.gripUsed))
                row(
                    "Braking to turning", comparison.lapGrip?.gap.map { format.g($0.lowestG) + " at least" },
                    comparison.referenceGrip?.gap.map { format.g($0.lowestG) + " at least" })
                row("Time in corner", format.seconds(lap.timeInCorner), format.seconds(reference.timeInCorner))
            }
            .font(.callout)
            Text(sources).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ name: String, _ lap: String?, _ reference: String?) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(lap ?? "–").monospacedDigit()
            Text(reference ?? "–").monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): this lap \(lap ?? "no reading"), reference \(reference ?? "no reading")")
    }

    /// "172 m before the apex"
    private func before(_ metres: Double?) -> String? {
        metres.map { "\(format.metres($0)) before" }
    }

    /// "78%, 96% at most": the corner's average and peak share of the car's grip.
    static func gripUsed(_ grip: GripUse.Corner) -> String {
        "\(GripWording.percent(grip.meanUsed)), \(GripWording.percent(grip.peakUsed)) at most"
    }

    /// "12 m after" / "4 m before" / "at the apex"
    private func relative(_ metres: Double?) -> String? {
        guard let metres else { return nil }
        if abs(metres) < 1 { return "at the apex" }
        return "\(format.metres(abs(metres))) \(metres > 0 ? "after" : "before")"
    }

    private var sources: String {
        let brake = comparison.lap.brakeSource?.displayName ?? "no braking found"
        let throttle = comparison.lap.throttleSource?.displayName ?? "no pick-up found"
        return "Distances are from the apex. Brakes read from \(brake); throttle from \(throttle)."
    }
}

/// Why Show Me moved nothing (#1080): the video open on the session has only its data.
struct NoClipNote: View {
    let add: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("The video has no clip, so it cannot show this corner.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("coaching.noClip")
            Spacer()
            Button("Add Clip…", action: add)
                .help("Add a clip to the video, or every file of one recording")
                .accessibilityIdentifier("coaching.addClip")
        }
    }
}

/// The speed through the corner, this lap against the reference, with its axes (#760): distance
/// from the apex in the user's distance unit, speed in their speed unit.
struct CornerSpeedChart: View {
    let analysis: CoachingAnalysis
    let comparison: CornerComparison
    let units: CoachingUnits
    var others: [LapProfile] = []
    /// A modest, fixed height that grows with the text size; never measured from itself.
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 140

    private struct Row: Identifiable {
        var id: String { "\(series)-\(fromApex)" }
        var series: String
        var fromApex: Double
        var speed: Double
    }

    private var metresPerUnit: Double { units.distance == .feet ? 0.3048 : 1 }

    /// The distance marks: round, about five, none within 8 % of the chart's ends.
    static func distanceTicks(in span: ClosedRange<Double>, metresPerUnit: Double) -> [Double] {
        DistanceTicks.positions(in: span, metresPerUnit: metresPerUnit, target: 5, inset: 0.08)
    }

    private func speed(_ metresPerSecond: Double) -> Double {
        TelemetryUnit.metersPerSecond.convert(metresPerSecond, to: units.speed) ?? metresPerSecond
    }

    var body: some View {
        let trace = CornerSpeedTrace(analysis: analysis, comparison: comparison, others: others)
        if !trace.isEmpty {
            let rows = rows(of: trace)
            Chart {
                ForEach(rows) { row in
                    LineMark(
                        x: .value("Distance from the apex", row.fromApex), y: .value("Speed", row.speed),
                        series: .value("Lap", row.series)
                    )
                    .foregroundStyle(style(of: row.series))
                    .lineStyle(StrokeStyle(lineWidth: row.series.hasPrefix("other") ? 1 : 2))
                }
                // As the map marks them: a circle at the brake point, a square at the slowest.
                ForEach(Array(trace.marks.enumerated()), id: \.offset) { _, mark in
                    PointMark(
                        x: .value("Distance from the apex", mark.fromApex), y: .value("Speed", speed(mark.speed))
                    )
                    .symbol(mark.kind == .brakePoint ? .circle : .square)
                    .symbolSize(30)
                    .foregroundStyle(mark.isReference ? Color.secondary : Color.accentColor)
                }
            }
            .chartXScale(domain: trace.span)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                // Kept in from the ends: a label centred on a mark at the edge was cut to "…" (#760).
                AxisMarks(values: Self.distanceTicks(in: trace.span, metresPerUnit: metresPerUnit)) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let metres = value.as(Double.self) { Text("\(Int((metres / metresPerUnit).rounded()))") }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let number = value.as(Double.self) { Text("\(Int(number.rounded()))") } }
                }
            }
            .chartXAxisLabel("Distance from the apex (\(units.distance.symbol))", alignment: .center)
            .chartYAxisLabel("Speed (\(units.speed.symbol))", position: .leading)
            .chartLegend(.hidden)
            .frame(height: height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Speed through turn \(comparison.label) in \(units.speed.symbol), by distance from the apex in "
                    + "\(units.distance.symbol)"
            )
            .accessibilityValue(spoken(trace))
            .accessibilityIdentifier("coaching.walkthrough.speedChart")
            .help(
                "Speed through the corner: this lap in the accent colour, \(analysis.reference.label) in grey, "
                    + "brake points as circles and the slowest points as squares. Distance runs from before the "
                    + "apex (negative) to after it.")
        }
    }

    private func rows(of trace: CornerSpeedTrace) -> [Row] {
        var rows: [Row] = []
        for (index, line) in trace.others.enumerated() {
            rows += line.map { Row(series: "other\(index)", fromApex: $0.fromApex, speed: speed($0.speed)) }
        }
        rows += trace.reference.map { Row(series: "reference", fromApex: $0.fromApex, speed: speed($0.speed)) }
        rows += trace.lap.map { Row(series: "lap", fromApex: $0.fromApex, speed: speed($0.speed)) }
        return rows
    }

    private func style(of series: String) -> Color {
        switch series {
        case "lap": .accentColor
        case "reference": .secondary
        default: Color.secondary.opacity(0.35)
        }
    }

    /// The slowest of each, in words: what VoiceOver says of the chart.
    private func spoken(_ trace: CornerSpeedTrace) -> String {
        let symbol = units.speed.symbol
        func slowest(_ line: [CornerSpeedTrace.Point]) -> String? {
            line.map(\.speed).min().map { "\(Int(speed($0).rounded())) \(symbol)" }
        }
        let parts = [
            slowest(trace.lap).map { "This lap's slowest \($0)" },
            slowest(trace.reference).map { "\(analysis.reference.label)'s slowest \($0)" },
        ]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }
}

/// Where a corner's time went, phase by phase: in the corner's detail and in its step of the
/// walkthrough (#458).
struct PhaseLossBars: View {
    let comparison: CornerComparison
    let units: CoachingUnits

    private var format: CoachingNotes.Formatter { CoachingNotes.Formatter(units: units) }

    var body: some View {
        let losses = CornerPhase.allCases.map { ($0, comparison.phaseLoss[$0] ?? 0) }
        let scale = max(losses.map { abs($0.1) }.max() ?? 0, 0.01)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Time lost by phase").font(.subheadline.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                ForEach(losses, id: \.0) { phase, loss in
                    GridRow {
                        Text(phase.displayName).frame(width: 60, alignment: .leading)
                        GeometryReader { geometry in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(loss > 0 ? Color.red : Color.green)
                                .frame(width: max(2, geometry.size.width * abs(loss) / scale))
                        }
                        .frame(height: 10)
                        Text((loss >= 0 ? "+" : "−") + format.seconds(abs(loss)))
                            .monospacedDigit().frame(width: 64, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        "\(phase.displayName): \(format.seconds(abs(loss))) \(loss >= 0 ? "lost" : "gained")")
                }
            }
        }
    }
}
