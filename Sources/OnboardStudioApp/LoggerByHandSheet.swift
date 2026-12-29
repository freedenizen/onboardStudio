import Charts
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The other logger's file **Line Up by Hand…** is open on (#936).
struct LoggerByHandRequest: Identifiable {
    let entry: LogbookEntry
    let file: LogbookEntry.SourceFile
    var id: SessionLogger { SessionLogger(file, of: entry) }
    var name: String { URL(fileURLWithPath: file.path).lastPathComponent }
}

/// Lines another logger's file up with its session by an offset in seconds, typed or nudged, with a channel both
/// recorded drawn from each file, the one over the other. **Line Up** keeps it as one step of the Logbook's Undo.
struct LoggerByHandSheet: View {
    /// Whatever it says, it stays this size, and fits a Logbook on a screen of 1,024 × 768 points.
    static let size = CGSize(width: 620, height: 500)

    enum Phase {
        case reading
        case unreadable(LoggerMatching.Outcome)
        case ready(LoggerByHand)
    }

    let request: LoggerByHandRequest
    let load: () async -> LoggerMatching.Read
    /// Keeps the line-up; `false` when it could not be.
    let save: (LoggerLineUp) -> Bool
    @State var phase = Phase.reading
    @State private var problem: String?
    @State private var typing = FieldTyping()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        content
            .frame(width: Self.size.width, height: Self.size.height)
            .environment(typing)
            .task {
                guard case .reading = phase else { return }
                switch await load() {
                case .read(let matching):
                    phase = .ready(LoggerByHand(matching, loggerName: request.name, before: request.file.lineUp))
                case .notRead(let why): phase = .unreadable(why)
                }
            }
    }

    /// What is in the sheet, at the height it needs.
    var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Line Up by Hand").font(.title2)
                HelpLink { HelpLinks.openGuide(at: .sessionLoggers) }
                    .controlSize(.small)
                    .help("A session's other loggers, in the user guide")
                    .accessibilityLabel("Help on a Session's Other Loggers")
                    .accessibilityIdentifier("loggerByHand.help")
            }
            Text("Slide \(request.name) along the session until both files show the same moment at the same time.")
                .font(.callout).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .truncationMode(.middle)
            switch phase {
            case .reading:
                ProgressView("Reading the files…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unreadable(let why):
                ContentUnavailableView(
                    "The Files Cannot Be Read", systemImage: "doc.questionmark",
                    description: Text(why.reason ?? "")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let state):
                LoggerByHandControls(state: Binding(get: { state }, set: { change(to: $0) }), loggerName: request.name)
            }
            buttons
        }
        .padding(20)
    }

    private func change(to state: LoggerByHand) {
        phase = .ready(state)
        problem = nil
    }

    private var buttons: some View {
        HStack {
            if let problem {
                Text(problem).font(.callout).accessibilityIdentifier("loggerByHand.problem")
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("loggerByHand.cancel")
            Button("Line Up") { Task { await finish() } }
                .keyboardShortcut(.defaultAction)
                .disabled(!canFinish)
                .accessibilityIdentifier("loggerByHand.done")
        }
    }

    /// What is being typed is not known yet: Line Up takes it first, and then looks again.
    private var canFinish: Bool {
        guard case .ready(let state) = phase else { return false }
        return typing.isTyping || state.isWithinSession
    }

    private func finish() async {
        await typing.settle()
        guard case .ready(let state) = phase, state.isWithinSession else { return }
        guard let lineUp = state.changed else { return dismiss() }
        if save(lineUp) { dismiss() } else { problem = "It could not be kept. The file may be off the session now." }
    }
}

/// The two channels, which of the session is shown, and the offset.
struct LoggerByHandControls: View {
    @Binding var state: LoggerByHand
    let loggerName: String

    /// Seconds a press moves the file by.
    private static let nudges = [-1, -0.1, 0.1, 1]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if state.role == nil {
                ContentUnavailableView(
                    "No Channel in Common", systemImage: "chart.xyaxis.line",
                    description: Text(
                        "No channel that both files recorded changes enough to compare, so there is nothing to draw. "
                            + "If you know how far apart the two clocks are, the offset can still be set.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                channelRow
                LoggerByHandChart(state: state, loggerName: loggerName)
                stretchRow
            }
            offsetRow
            VStack(alignment: .leading, spacing: 2) {
                Text(state.place).accessibilityIdentifier("loggerByHand.place")
                Text(state.match ?? " ").accessibilityIdentifier("loggerByHand.match")
                    .accessibilityHidden(state.match == nil)
            }
            .font(.callout)
            .lineLimit(2)
            .truncationMode(.middle)
        }
    }

    private var channelRow: some View {
        HStack {
            Picker("Channel", selection: $state.role) {
                ForEach(state.matching.roles, id: \.self) { Text($0.pickerTitle).tag(ChannelRole?.some($0)) }
            }
            .fixedSize()
            .accessibilityIdentifier("loggerByHand.channel")
            Spacer()
            Label("This session", systemImage: "line.diagonal").foregroundStyle(.secondary)
            Label(loggerName, systemImage: "line.diagonal").foregroundStyle(Color.accentColor)
                .lineLimit(1).truncationMode(.middle)
        }
    }

    private var stretchRow: some View {
        HStack {
            Picker("Show", selection: $state.shown) {
                Text("Whole Session").tag(Double?.none)
                ForEach(state.stretches, id: \.self) { seconds in
                    Text(Self.title(ofStretch: seconds)).tag(Double?.some(seconds))
                }
            }
            .fixedSize()
            .help("How much of the session is drawn. Look closely to place the file to a tenth of a second")
            .accessibilityIdentifier("loggerByHand.stretch")
            if state.shown != nil {
                Slider(
                    value: Binding(get: { state.middle }, set: { state.look(at: $0) }), in: state.middles
                )
                .help("Which part of the session is drawn")
                .accessibilityLabel("Part of the Session")
                .accessibilityValue(Self.clock(state.middle))
                .accessibilityIdentifier("loggerByHand.middle")
            }
        }
        // The slider is the taller of the two, and comes and goes.
        .frame(height: 24)
    }

    private var offsetRow: some View {
        HStack {
            Text("Offset").accessibilityHidden(true)
            NumberField("", value: $state.offset, step: 0.01, grouped: false)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
                .help(
                    "Seconds from the start of the session to the start of \(loggerName). ↑ and ↓ move it a hundredth"
                )
                .accessibilityLabel("Offset in Seconds")
                .accessibilityIdentifier("loggerByHand.offset")
            Text("s").accessibilityHidden(true)
            ControlGroup {
                ForEach(Self.nudges, id: \.self) { seconds in
                    Button(Self.title(ofNudge: seconds)) { state.nudge(by: seconds) }
                        .buttonRepeatBehavior(.enabled)
                        .help("Move \(loggerName) \(Self.words(ofNudge: seconds))")
                        .accessibilityLabel("Move \(Self.words(ofNudge: seconds))")
                        .accessibilityIdentifier("loggerByHand.nudge.\(seconds)")
                }
            }
            .fixedSize()
        }
    }

    static func title(ofStretch seconds: Double) -> String {
        seconds >= 60
            ? (seconds == 60 ? "1 Minute" : "\(Int(seconds / 60)) Minutes") : "\(Int(seconds)) Seconds"
    }

    static func title(ofNudge seconds: Double) -> String {
        (seconds < 0 ? "−" : "+") + abs(seconds).formatted() + " s"
    }

    static func words(ofNudge seconds: Double) -> String {
        "\(abs(seconds).formatted()) \(abs(seconds) == 1 ? "second" : "seconds") \(seconds < 0 ? "earlier" : "later")"
    }

    static func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    /// Where the time is written below the traces: whole seconds, minutes or hours, at most seven of them.
    static func marks(in span: ClosedRange<Double>) -> [Double] {
        let length = span.upperBound - span.lowerBound
        let step = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1_800, 3_600].first { length / $0 <= 6 } ?? 7_200
        return Array(stride(from: (span.lowerBound / step).rounded(.up) * step, through: span.upperBound, by: step))
    }
}

/// The channel from each file, the one over the other, against the session's time.
struct LoggerByHandChart: View {
    let state: LoggerByHand
    let loggerName: String

    var body: some View {
        let traces = state.traces(columns: 300)
        let title = state.role?.pickerTitle ?? ""
        Chart {
            ForEach(Array((traces?.own.points ?? []).enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("Time", point.time), y: .value(title, point.height), series: .value("File", "own"))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            ForEach(Array((traces?.logger.points ?? []).enumerated()), id: \.offset) { _, point in
                LineMark(
                    x: .value("Time", point.time), y: .value(title, point.height), series: .value("File", "logger")
                )
                .foregroundStyle(Color.accentColor)
                .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: state.span)
        .chartYScale(domain: 0...1)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: LoggerByHandControls.marks(in: state.span)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let seconds = value.as(Double.self) { Text(LoggerByHandControls.clock(seconds)) }
                }
            }
        }
        .chartLegend(.hidden)
        // A line runs to the reading just outside the span; the plot ends where its axis does.
        .chartPlotStyle { $0.clipped() }
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity)
        .help("Each file's \(title), from its lowest reading to its highest")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) of This Session and of \(loggerName)")
        .accessibilityValue(spoken)
        .accessibilityIdentifier("loggerByHand.chart")
    }

    private var spoken: String {
        let (from, to) = (state.span.lowerBound, state.span.upperBound)
        let shown = "From \(LoggerByHandControls.clock(from)) to \(LoggerByHandControls.clock(to))."
        return [shown, state.match].compactMap(\.self).joined(separator: " ")
    }
}
