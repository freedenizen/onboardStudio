import Charts
import ProjectModel
import SwiftUI

/// The consistency chart (#353): each session's spread of flying laps, and a word for the sessions
/// with too few of them for one (#760).
extension LogbookTrendsView {
    // MARK: - Consistency

    var consistency: some View {
        let layout = layout
        let placed = zip(points, layout.positions)
        let spreads = placed.filter { $0.0.spread != nil }
        // Sessions with too few flying laps for a spread: a hollow mark on the baseline says
        // which, and the line under the chart says why, where they were blank slots (#760).
        let barless = placed.filter { $0.0.spread == nil }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Consistency: spread of the flying laps").font(.subheadline.weight(.semibold))
            if spreads.isEmpty {
                Text(LogbookTrends.noSpreadNote()).font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("logbook.trends.consistency.none")
            } else {
                // One bar per session at the lap chart's positions; by day, a day's bars stacked (#424).
                Chart {
                    layout.dayRules
                    ForEach(spreads, id: \.0.entryID) { point, position in
                        BarMark(
                            x: .value("Session", position), y: .value("Spread", point.spread ?? 0), width: .fixed(10)
                        )
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                    }
                    ForEach(barless, id: \.0.entryID) { point, position in
                        let label = LogbookTrends.missingSpreadLabel(session: sessionName(point, layout: layout))
                        PointMark(x: .value("Session", position), y: .value("Spread", 0))
                            .symbolSize(0)
                            .accessibilityLabel(label)
                            .annotation(position: .overlay, alignment: .bottom, spacing: 0) {
                                Image(systemName: "circle")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .help(label)
                                    // The mark itself carries the words for VoiceOver.
                                    .accessibilityHidden(true)
                            }
                    }
                    ForEach(spreadGoals, id: \.id) { goal in
                        RuleMark(y: .value("Goal", goal.target.value))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartXScale(domain: layout.domain)
                .chartXAxis { layout.dayAxis }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            Text("\(value.as(Double.self) ?? 0, format: .number) s").monospacedDigit()
                                .frame(width: Self.yAxisWidth, alignment: .leading)
                        }
                    }
                }
                .frame(height: 120)
                .accessibilityLabel("Consistency by visit")
                .accessibilityValue(
                    placed.map { point, _ in
                        point.spread.map { "\(layout.label(point.date)) \(String(format: "%.2f", $0)) seconds" }
                            ?? LogbookTrends.missingSpreadLabel(session: sessionName(point, layout: layout))
                    }
                    .joined(separator: ", ")
                )
                .accessibilityIdentifier("logbook.trends.consistency")
                Text(LogbookTrends.spreadCaption())
                    .font(.caption).foregroundStyle(.secondary)
                if let missing = LogbookTrends.missingSpreadNote(missing: barless.count) {
                    Text(missing).font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("logbook.trends.consistency.missing")
                }
                if !spreadGoals.isEmpty {
                    Text(goalCaption(spreadGoals)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// A session as the consistency marks name it: its day, and its time when the day had others.
    func sessionName(_ point: LogbookTrends.Point, layout: TrendsChartLayout) -> String {
        let calendar = Calendar.current
        let sharesItsDay = points.contains {
            $0.entryID != point.entryID && calendar.isDate($0.date, inSameDayAs: point.date)
        }
        let day = layout.label(point.date)
        return sharesItsDay ? "\(day) at \(point.date.formatted(date: .omitted, time: .shortened))" : day
    }
}
