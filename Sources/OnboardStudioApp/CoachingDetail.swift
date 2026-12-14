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
    /// `nil` when the reference cannot be filmed: a spliced lap, or a file without a camera.
    let compareInVideo: (() -> Void)?
    /// The lap being read, for the traffic mark's label.
    var lapNumber: Int?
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
                            .help("Lay the project out with both laps' pictures over this corner")
                            .accessibilityIdentifier("coaching.compareInVideo")
                    }
                }
                if let markTraffic, let lapNumber {
                    CornerMarkPicker(
                        comparison: comparison, referencePhrase: analysis.referencePhrase, lapNumber: lapNumber,
                        mark: markTraffic)
                }
                if let suggestion = comparison.suggestion, let answerSuggestion {
                    TrafficSuggestionNote(suggestion: suggestion, units: units) { answerSuggestion(suggestion, $0) }
                }
                PhaseLossBars(comparison: comparison, units: units)
                CornerLinesView(analysis: analysis, comparison: comparison, units: units, others: others)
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

/// The two lines through the corner, drawn from GPS, with the brake points and slowest points
/// marked. A relative picture, not a survey: lap-to-lap spread is about a metre and absolute
/// accuracy one to three, and the help tag says so.
struct CornerLinesView: View {
    let analysis: CoachingAnalysis
    let comparison: CornerComparison
    let units: CoachingUnits
    var others: [LapProfile] = []

    struct Mark {
        var point: CGPoint
        var isReference: Bool
        var isBrake: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .frame(height: 200)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(accessibilityDescription)
            .help(
                "The two lines through the corner from GPS, this lap in the accent colour. Lap-to-lap spread is about "
                    + "a metre and absolute accuracy one to three, so read the lines relative to each other.")
            // Rows of whole entries: an `HStack` shared the width out and broke each over two lines,
            // one of them inside a word (#457).
            FlowLayout {
                Group {
                    Label("This lap", systemImage: "line.diagonal").foregroundStyle(Color.accentColor)
                    Label(analysis.reference.label, systemImage: "line.diagonal").foregroundStyle(.secondary)
                    if !others.isEmpty {
                        Label("Other laps", systemImage: "line.diagonal").foregroundStyle(.tertiary)
                    }
                    Label("Brake point", systemImage: "circle.fill")
                    Label("Slowest", systemImage: "square.fill")
                }
                .lineLimit(1)
                .padding(.trailing, 6)
            }
            .font(.caption).foregroundStyle(.secondary)
            if let offset = analysis.delta.lateralOffset(atDistance: comparison.reference.corner.apexDistance) {
                let format = CoachingNotes.Formatter(units: units)
                let side = offset > 0 ? "right" : "left"
                let distance = format.metres(abs(offset))
                // Wrapped in full: in the walkthrough's column, at the window's first size, it was cut
                // to one line with nothing to give the rest (#870).
                Text("At the apex this lap ran \(distance) to the \(side) of \(analysis.referencePhrase)'s line.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var accessibilityDescription: String {
        let lines = lines()
        let all = lines.reference + lines.lap
        var across = ""
        if let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(), let minY = all.map(\.y).min(),
            let maxY = all.map(\.y).max()
        {
            let format = CoachingNotes.Formatter(units: units)
            across = " It shows about \(format.metres(max(maxX - minX, maxY - minY))) from side to side."
        }
        return "Map of turn \(comparison.label): this lap's line and \(analysis.reference.label)'s line, "
            + "with the brake points and slowest points marked.\(across)"
    }

    /// 1 for metres, 0.3048 for feet: the unit the scale bar is round in.
    private var metresPerUnit: Double { units.distance == .feet ? 0.3048 : 1 }

    struct Lines {
        var reference: [CGPoint] = []
        var lap: [CGPoint] = []
        var others: [[CGPoint]] = []
        var marks: [Mark] = []
    }

    /// Both lines over the corner and a little either side, in metres about the reference's apex.
    func lines() -> Lines {
        let corner = comparison.reference.corner
        guard let apex = analysis.reference.position(atDistance: corner.apexDistance) else { return Lines() }
        let perLatitude = 110_540.0
        let perLongitude = 111_320.0 * cos(apex.latitude * .pi / 180)
        func local(_ position: (latitude: Double, longitude: Double)) -> CGPoint {
            CGPoint(
                x: (position.longitude - apex.longitude) * perLongitude,
                y: (position.latitude - apex.latitude) * perLatitude)
        }
        let margin = 80.0
        let from = max(0, min(comparison.reference.phaseStart, corner.startDistance) - margin)
        let to = min(analysis.reference.lengthMeters, corner.endDistance + margin)
        var reference: [CGPoint] = []
        var lap: [CGPoint] = []
        var otherLines = Array(repeating: [CGPoint](), count: others.count)
        var distance = from
        while distance <= to {
            if let position = analysis.reference.position(atDistance: distance) { reference.append(local(position)) }
            let onLap = analysis.delta.lapDistance(atReferenceDistance: distance)
            if let position = analysis.lap.position(atDistance: onLap) { lap.append(local(position)) }
            // The other laps by distance: same session, same line to a metre, which is the point.
            for (index, other) in others.enumerated() {
                if let position = other.position(atDistance: distance) { otherLines[index].append(local(position)) }
            }
            distance += 2
        }
        var marks: [Mark] = []
        func mark(_ metrics: CornerMetrics, profile: LapProfile, isReference: Bool) {
            let apexDistance = metrics.corner.apexDistance
            if let brake = metrics.brakePointMeters, let position = profile.position(atDistance: apexDistance - brake) {
                marks.append(Mark(point: local(position), isReference: isReference, isBrake: true))
            }
            if let position = profile.position(atDistance: apexDistance + metrics.minimumSpeedMeters) {
                marks.append(Mark(point: local(position), isReference: isReference, isBrake: false))
            }
        }
        mark(comparison.reference, profile: analysis.reference, isReference: true)
        mark(comparison.lap, profile: analysis.lap, isReference: false)
        return Lines(reference: reference, lap: lap, others: otherLines, marks: marks)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let lines = lines()
        let (reference, lap, marks) = (lines.reference, lines.lap, lines.marks)
        let all = reference + lap + lines.others.flatMap { $0 }
        guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(), let minY = all.map(\.y).min(),
            let maxY = all.map(\.y).max()
        else { return }
        let padding = 14.0
        let span = max(maxX - minX, maxY - minY, 1)
        let scale = (min(size.width, size.height) - 2 * padding) / span
        let offsetX = (size.width - (maxX - minX) * scale) / 2
        let offsetY = (size.height - (maxY - minY) * scale) / 2
        func place(_ point: CGPoint) -> CGPoint {
            // North up: y grows downwards on screen.
            CGPoint(x: offsetX + (point.x - minX) * scale, y: size.height - offsetY - (point.y - minY) * scale)
        }
        func path(_ points: [CGPoint]) -> Path {
            var path = Path()
            guard let first = points.first else { return path }
            path.move(to: place(first))
            for point in points.dropFirst() { path.addLine(to: place(point)) }
            return path
        }
        for other in lines.others { context.stroke(path(other), with: .color(.secondary.opacity(0.35)), lineWidth: 1) }
        context.stroke(path(reference), with: .color(.secondary), lineWidth: 2)
        context.stroke(path(lap), with: .color(.accentColor), lineWidth: 2)
        drawScale(in: &context, size: size, pointsPerMetre: scale, padding: padding)
        for mark in marks {
            let at = place(mark.point)
            let rect = CGRect(x: at.x - 4, y: at.y - 4, width: 8, height: 8)
            let shading: GraphicsContext.Shading = .color(mark.isReference ? .secondary : .accentColor)
            if mark.isBrake {
                context.fill(Path(ellipseIn: rect), with: shading)
            } else {
                context.fill(Path(rect), with: shading)
            }
        }
    }
}

extension CornerLinesView {
    /// A scale bar in the bottom corner, a round length in the user's distance unit (#760): the
    /// map had no numbers and no unit.
    func drawScale(in context: inout GraphicsContext, size: CGSize, pointsPerMetre: Double, padding: Double) {
        guard pointsPerMetre > 0 else { return }
        let metres = DistanceTicks.scaleLength(atMost: size.width / 4 / pointsPerMetre, metresPerUnit: metresPerUnit)
        guard metres > 0 else { return }
        let length = metres * pointsPerMetre
        let y = size.height - 8
        var bar = Path()
        bar.move(to: CGPoint(x: padding, y: y - 4))
        bar.addLine(to: CGPoint(x: padding, y: y))
        bar.addLine(to: CGPoint(x: padding + length, y: y))
        bar.addLine(to: CGPoint(x: padding + length, y: y - 4))
        context.stroke(bar, with: .color(.secondary), lineWidth: 1)
        let label = "\(Int((metres / metresPerUnit).rounded())) \(units.distance.symbol)"
        context.draw(
            Text(label).font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: padding, y: y - 5),
            anchor: .bottomLeading)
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
