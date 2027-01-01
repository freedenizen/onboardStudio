import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// Marking a corner as held up by traffic or a flag (#571).
extension CoachingContent {
    /// Marks the stretch the corner was read over on this lap as `kind`, or clears any mark there
    /// when `kind` is `nil`: one undo step, and the reading leaves the corner out from then on.
    func setTraffic(
        _ kind: TrafficSpan.Kind?, corner index: Int, analysis: CoachingAnalysis, selection: CoachingSelection
    ) {
        guard let comparison = analysis.corners.first(where: { $0.index == index }) else { return }
        let times = analysis.sessionTimes(of: comparison)
        var settings = selection.settings
        settings.traffic = settings.traffic.marking(times.lowerBound, times.upperBound, as: kind)
        guard settings.traffic != selection.traffic else { return }
        source.setSettings(settings, undoName: Self.undoName(for: kind), undo: undoManager)
    }

    /// Answers a traffic suggestion (#572): marks the corner as traffic, over the corner's stretch
    /// and the suggestion's together, or dismisses it so it is not offered again. One undo step.
    func answer(
        _ suggestion: TrafficSuggestion, isTraffic: Bool, analysis: CoachingAnalysis, selection: CoachingSelection
    ) {
        var settings = selection.settings
        if isTraffic {
            guard let comparison = analysis.corners.first(where: { $0.index == suggestion.corner }) else { return }
            let times = analysis.sessionTimes(of: comparison)
            settings.traffic = settings.traffic.marking(
                min(times.lowerBound, suggestion.window.start), max(times.upperBound, suggestion.window.end),
                as: .traffic)
            source.setSettings(settings, undoName: Self.undoName(for: .traffic), undo: undoManager)
        } else {
            settings.dismissedTraffic.append(suggestion.window)
            source.setSettings(settings, undoName: "Dismiss Traffic Suggestion", undo: undoManager)
        }
    }

    /// Where another car's log in the Logbook puts it close ahead (#574): every session that could
    /// have shared the track with this one, read against it.
    func carsAhead(in session: TelemetrySession, input: Input) async -> [CarAhead] {
        guard session.hasPosition, let range = session.timeRange,
            let start = session.epoch(forSessionTime: range.lowerBound),
            let end = session.epoch(forSessionTime: range.upperBound)
        else { return [] }
        let logbook = LogbookModel.shared
        let others = LogbookReferences.sharingTheTrack(
            at: source.circuitKey(for: session), during: start...end, in: logbook.entries,
            excluding: source.ownContentHash, path: input.source.path)
        var found: [CarAhead] = []
        // A run that another lap's Coach has cancelled reads on to its end: it leaves the count of
        // the run that replaced it alone.
        if !others.isEmpty { othersRead = (0, others.count) }
        defer { if !Task.isCancelled { othersRead = nil } }
        for (index, entry) in others.enumerated() {
            defer { if !Task.isCancelled { othersRead = (index + 1, others.count) } }
            guard let other = await logbook.session(for: entry), other.hasAbsoluteTime else { continue }
            let car = entry.car.isEmpty ? "other car" : entry.car
            found += await Task.detached(priority: .userInitiated) {
                CarsAhead.following(in: session, behind: other, car: car)
            }.value
        }
        return found
    }

    static func undoName(for kind: TrafficSpan.Kind?) -> String {
        switch kind {
        case .traffic: "Mark Traffic"
        case .flag: "Mark Flag"
        case nil: "Clear Traffic Mark"
        }
    }
}

/// What a corner was marked as on the lap being read, as the detail's picker offers it.
enum CornerMark: Hashable, CaseIterable {
    case none
    case traffic
    case flag

    init(_ traffic: CornerTraffic?) {
        switch traffic {
        case let traffic? where traffic.onLap: self = traffic.kind == .flag ? .flag : .traffic
        default: self = .none
        }
    }

    var kind: TrafficSpan.Kind? {
        switch self {
        case .none: nil
        case .traffic: .traffic
        case .flag: .flag
        }
    }

    var title: String {
        switch self {
        case .none: "Driven Freely"
        case .traffic: "Held Up by Traffic"
        case .flag: "Under a Flag"
        }
    }
}

/// The detail's control for marking the corner, and what a mark means for the reading.
struct CornerMarkPicker: View {
    let comparison: CornerComparison
    let referencePhrase: String
    let lapNumber: Int
    let mark: (TrafficSpan.Kind?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(
                "On lap \(lapNumber):",
                selection: Binding(get: { CornerMark(comparison.traffic) }, set: { mark($0.kind) })
            ) {
                ForEach(CornerMark.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("Mark this corner as held up by traffic or a flag, so the coaching leaves it out")
            .accessibilityIdentifier("coaching.trafficMark")
            if let traffic = comparison.traffic {
                Text(explanation(traffic))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.trafficNote")
            }
        }
    }

    private func explanation(_ traffic: CornerTraffic) -> String {
        let leftOut = "It is not an opportunity and does not count towards consistency."
        if traffic.onLap { return "Lap \(lapNumber) was \(traffic.kind.phrase) here. " + leftOut }
        return "\(referencePhrase.prefix(1).uppercased() + referencePhrase.dropFirst()) was \(traffic.kind.phrase) "
            + "here, so the two are not compared. " + leftOut
    }
}

/// The walkthrough's way to leave a corner out: it was traffic or a flag, not the driving.
struct LeaveCornerOutMenu: View {
    let mark: (TrafficSpan.Kind) -> Void

    var body: some View {
        Menu("Leave This Corner Out") {
            Button("Held Up by Traffic") { mark(.traffic) }
            Button("Under a Flag") { mark(.flag) }
        }
        .fixedSize()
        .help("This corner was not driven as you chose: mark it, and the coaching leaves it out")
        .accessibilityIdentifier("coaching.walkthrough.leaveOut")
    }
}

/// The corners a mark leaves out of the reading, said under the lap's sentence.
struct LeftOutCorners: View {
    let analysis: CoachingAnalysis
    let source: any CoachingSource

    var body: some View {
        let leftOut = analysis.corners.filter { $0.traffic != nil }
        if !leftOut.isEmpty {
            Text(
                "Left out, marked as traffic or a flag: "
                    + leftOut.map { "Turn \($0.label)" }.formatted(.list(type: .and)) + "."
            )
            .font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("coaching.walkthrough.leftOut")
            AnyView(source.ownTrafficNote)
        }
    }
}

/// What the telemetry suggests about a corner (#572), with the two answers to it. Said as a
/// question: the same lift is a car in the way or a mistake, and only the video can tell.
struct TrafficSuggestionNote: View {
    let suggestion: TrafficSuggestion
    let units: CoachingUnits
    /// Without a clip there is nothing to look at: only the driver knows (#1080).
    let hasClip: Bool
    let answer: (_ isTraffic: Bool) -> Void

    static func advice(hasClip: Bool) -> String {
        (hasClip ? "If the clip shows a car in the way" : "If a car was in the way")
            + ", mark it and the coaching leaves this corner out."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Traffic?").font(.headline)
                    Text(
                        suggestion.sentence(units: units) + ". " + Self.advice(hasClip: hasClip)
                    )
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.trafficSuggestion")
                }
            } icon: {
                Image(systemName: "car.2").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            HStack {
                Button("Mark as Traffic") { answer(true) }
                    .help("A car was in the way: leave this corner out of the coaching")
                    .accessibilityIdentifier("coaching.trafficSuggestion.mark")
                Button("Not Traffic") { answer(false) }
                    .help("The driving was your own: stop suggesting traffic here")
                    .accessibilityIdentifier("coaching.trafficSuggestion.dismiss")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }
}

/// The corners of the lap the telemetry suggests were traffic (#572), said under the lap's sentence.
struct SuggestedCorners: View {
    let analysis: CoachingAnalysis
    var lapNumber = 0
    /// Leaves the whole lap out as traffic (#554), for a lap spent behind another car; `nil` once
    /// it is left out, or where it cannot be.
    var leaveLapOut: (() -> Void)?

    var body: some View {
        let suggested = analysis.corners.filter { $0.suggestion != nil }
        if !suggested.isEmpty {
            suggestion(suggested)
            if let leaveLapOut {
                Button("Leave Lap \(lapNumber) Out") { leaveLapOut() }
                    .help(
                        "The lap was spent behind traffic: leave it out of the best, optimal and rolling laps and "
                            + "the consistency figures"
                    )
                    .accessibilityIdentifier("coaching.walkthrough.leaveLapOut")
            }
        }
    }

    private func suggestion(_ suggested: [CornerComparison]) -> some View {
        Group {
            Label {
                Text(
                    (suggested.count == 1 ? "Possibly traffic: " : "Possibly traffic in ")
                        + suggested.map { "Turn \($0.label)" }.formatted(.list(type: .and))
                        + ". Check the clip before you trust "
                        + (suggested.count == 1 ? "its note." : "their notes.")
                )
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("coaching.walkthrough.suggested")
            } icon: {
                Image(systemName: "car.2").accessibilityHidden(true)
            }
            .font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// The foot of a walkthrough corner step: the telemetry's suggestion for it, if any (#572), and
/// the way to leave it out (#571).
struct CornerTrafficControls: View {
    let corner: CornerComparison
    let units: CoachingUnits
    let hasClip: Bool
    let markTraffic: ((CornerComparison, TrafficSpan.Kind) -> Void)?
    let answerSuggestion: ((TrafficSuggestion, Bool) -> Void)?

    var body: some View {
        if let suggestion = corner.suggestion, let answerSuggestion {
            TrafficSuggestionNote(suggestion: suggestion, units: units, hasClip: hasClip) {
                answerSuggestion(suggestion, $0)
            }
            .padding(.top, 4)
        }
        if let markTraffic {
            LeaveCornerOutMenu { markTraffic(corner, $0) }
        }
    }
}

/// *Reading the laps…*, and while the day's other sessions are read for the cars ahead, how many
/// of them have been: the wait had no length, twenty seconds with a spinner (#895).
struct ReadingLapsView: View {
    let othersRead: (done: Int, of: Int)?

    var body: some View {
        Group {
            if let othersRead {
                ProgressView(value: Double(othersRead.done), total: Double(max(othersRead.of, 1))) {
                    Text("Reading the laps…")
                } currentValueLabel: {
                    Text(Self.words(othersRead))
                }
                .frame(maxWidth: 320)
            } else {
                ProgressView("Reading the laps…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("coaching.reading")
    }

    /// "The day's other sessions, for cars close ahead: 2 of 5".
    static func words(_ read: (done: Int, of: Int)) -> String {
        "The day's other sessions, for cars close ahead: \(read.done) of \(read.of)"
    }
}
