import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The sessions, sortable by any column. Several can be selected, right-clicked and dragged onto a
/// day in the sidebar (#454).
struct LogbookTable<RowMenu: View>: View {
    let entries: [LogbookEntry]
    /// The sessions that set a personal best when they were driven (#351), and whether each still
    /// holds it (#422).
    var bests: [UUID: PersonalBestBadge] = [:]
    /// Each session's number on its day (#773), counted over the whole logbook, not the rows shown.
    var sessionNumbers: [UUID: Int] = [:]
    /// Settings ▸ Units ▸ Temperature, as the window observes it (#758).
    var temperature: TemperatureDisplayUnit = LogbookWindow.temperatureUnit
    @Binding var selection: Set<UUID>
    @Binding var sortOrder: [KeyPathComparator<LogbookEntry>]
    /// The right-click menu of the sessions clicked: the selection, when the row is in it.
    @ViewBuilder let menu: (Set<UUID>) -> RowMenu

    var body: some View {
        Table(of: LogbookEntry.self, selection: $selection, sortOrder: $sortOrder) {
            columns
        } rows: {
            ForEach(entries) { entry in
                TableRow(entry).draggable(LogbookSessionDrag(id: entry.id))
            }
        }
        .contextMenu(forSelectionType: UUID.self, menu: menu)
        .background(TableHeaderHelp.logbookSessions)
        .accessibilityIdentifier("logbook.table")
    }

    @TableColumnBuilder<LogbookEntry, KeyPathComparator<LogbookEntry>> private var columns:
        some TableColumnContent<LogbookEntry, KeyPathComparator<LogbookEntry>>
    {
        // First, as Mail's flags are: a personal best stays in view however narrow the
        // table is; last, it was the first column a narrow table scrolled away (#503).
        TableColumn("PB") { entry in
            switch bests[entry.id] {
            case .current:
                Image(systemName: "star.fill").foregroundStyle(.yellow)
                    .accessibilityLabel("Personal best")
                    .help("Your personal best at this circuit, overall or in this car")
            case .former:
                Image(systemName: "star").foregroundStyle(.secondary)
                    .accessibilityLabel("Former personal best")
                    .help("A personal best at this circuit when it was driven, since beaten")
            case nil: EmptyView()
            }
        }
        .width(min: 28, ideal: 32)
        // The time too: a day's sessions all share its date, and only the time tells them apart (#564).
        // The date the session counts on, so a day whose date was corrected shows it here too;
        // sorted by day, then its own time, the undated at the foot (#790, #693).
        TableColumn("Date", value: \.dateOrder, comparator: OptionalComparator()) { entry in
            Text(dateText(of: entry))
        }
        .width(min: 130, ideal: 160)
        // Beside the date, so the two read as when it was driven: the day, then which of its
        // sessions. Sorted by day, then number, so several days' sessions never interleave (#773).
        TableColumn("Session", value: \.sessionPlace, comparator: OptionalComparator()) { entry in
            Group {
                if let number = sessionNumbers[entry.id] {
                    Text("\(number)").monospacedDigit().accessibilityLabel("Session \(number)")
                } else {
                    Text("—").foregroundStyle(.secondary).accessibilityLabel("On no track day")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityIdentifier("logbook.sessionNumber")
        }
        .width(min: 56, ideal: 62)
        // The best lap before the circuit: at the size the window first opens, 1,000 points, the
        // table shows four columns, and the lap time is what a driver looks for (#790).
        TableColumn("Best", value: \.bestLap, comparator: OptionalDoubleComparator()) { entry in
            Text(entry.bestLap.map { TimeParsing.lapTimeString($0) } ?? "—").monospacedDigit()
        }
        .width(min: 70, ideal: 80)
        // The circuit the session names, and a dash when it names none: the file's name stood
        // here, as if it were a place, for a session the sidebar files under "No circuit" (#667).
        TableColumn("Circuit", value: \.namedCircuit) { entry in
            if entry.namedCircuit.isEmpty {
                Text("—").foregroundStyle(.secondary).accessibilityLabel(LogbookScope.noCircuit)
            } else {
                Text(entry.namedCircuit)
            }
        }
        .width(min: 110, ideal: 150)
        TableColumn("Car", value: \.car).width(min: 70, ideal: 100)
        TableColumn("Laps", value: \.completeLapCount) { entry in Text("\(entry.completeLapCount)") }
            .width(min: 40, ideal: 50)
        // Optimal and rolling as one: a table's builder takes ten columns at most.
        Group {
            TableColumn("Optimal", value: \LogbookEntry.optimalLap, comparator: OptionalDoubleComparator()) { entry in
                Text(entry.optimalLap.map { TimeParsing.lapTimeString($0) } ?? "—").monospacedDigit()
            }
            .width(min: 70, ideal: 80)
            TableColumn("Rolling", value: \LogbookEntry.fastestRollingLap, comparator: OptionalDoubleComparator()) {
                entry in
                Text(entry.fastestRollingLap.map { TimeParsing.lapTimeString($0) } ?? "—").monospacedDigit()
            }
            .width(min: 70, ideal: 80)
        }
        TableColumn("GPS", value: \.gpsRank) { entry in GPSRatingBadge(entry: entry) }
            .width(min: 34, ideal: 40)
        TableColumn("Conditions", value: \.conditions.summary) { entry in
            Text(entry.conditions.summary(temperature: temperature))
        }
        .width(min: 90, ideal: 140)
    }

    /// When the session was driven: the date it counts on — its day's — at its own time; with no
    /// time when its file gave none (#667); a dash only when it is on no day either.
    private func dateText(of entry: LogbookEntry) -> String {
        guard let shown = entry.shownWhen else { return "—" }
        return shown.date.formatted(date: .abbreviated, time: shown.hasTime ? .shortened : .omitted)
    }
}

/// Sorts optionals with the unknown last whichever way the column points.
nonisolated struct OptionalDoubleComparator: SortComparator {
    var order: SortOrder = .forward
    func compare(_ lhs: Double?, _ rhs: Double?) -> ComparisonResult {
        let a = lhs ?? .infinity
        let b = rhs ?? .infinity
        let result: ComparisonResult = a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
        return order == .forward ? result : result.reversed
    }
}

/// Sorts optionals with `nil` last whichever way the column points.
nonisolated struct OptionalComparator<Value: Comparable>: SortComparator {
    var order: SortOrder = .forward
    func compare(_ lhs: Value?, _ rhs: Value?) -> ComparisonResult {
        switch (lhs, rhs) {
        case (nil, nil): return .orderedSame
        case (nil, _): return .orderedDescending
        case (_, nil): return .orderedAscending
        case let (a?, b?):
            let result: ComparisonResult = a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
            return order == .forward ? result : result.reversed
        }
    }
}

nonisolated extension ComparisonResult {
    var reversed: ComparisonResult {
        switch self {
        case .orderedAscending: .orderedDescending
        case .orderedDescending: .orderedAscending
        case .orderedSame: .orderedSame
        }
    }
}

/// One session: the numbers, the laps, the projects, and the ways in.
struct LogbookDetail: View {
    let entry: LogbookEntry
    /// The clips of its day that are its picture (#394).
    var clips: [ClipRecord] = []
    let hasProject: Bool
    /// What New Project from Template offers, read when the menu opens.
    var templates: () -> [ProjectTemplate] = { ProjectTemplate.builtIn }
    /// A new project from the session, laid out with the template (`nil`: blank).
    let newProject: (ProjectTemplate?) -> Void
    /// The Coaching window on this session, with no project (#396).
    var coach: () -> Void = {}
    /// The Coaching window on this session against another of the logbook's (#397).
    var compare: (LogbookEntry) -> Void = { _ in }
    /// The logbook's other sessions at this circuit: the personal best and the last visit, first.
    var comparisons: [(title: String, entry: LogbookEntry)] = []
    /// A project from the session laid out for a debrief, with the sheet up (#397).
    var debrief: () -> Void = {}
    /// The session's laps raced round the circuit in 3D (#415).
    var replay: () -> Void = {}
    var analyse: () -> Void = {}
    var exportTelemetry: () -> Void = {}
    let addToProject: () -> Void
    let save: (LogbookEntry) -> Void
    /// The car's grip in the session's conditions (#558), when the logbook has read some.
    var gripLimit: CarGripLimit?
    /// The driver's GPS thresholds (#555), which decide whether grip is read at all (#890).
    @AppStorage(Preferences.gpsThresholds.key) private var gpsThresholds = Preferences.gpsThresholds.unset
    /// The cars the logbook names, for correcting this session's without retyping (#453).
    var knownCars: [String] = []
    var knownConfigurations: [String] = []  // named at the session's circuit (#549)
    /// The personal best at this session's circuit (#351) and how many track days the logbook has
    /// there (#426).
    var personalBest: PersonalBest?
    var visits = 0
    /// Its number on its day and how many sessions the day has (#773): "Session 3 of 9".
    var numberOnDay: (number: Int, of: Int)?
    /// For a session in runs (#552): the logbook's other courses, and what renaming the course,
    /// joining another or starting a new one does.
    var otherCourses: [CourseTag] = []
    var renameCourse: (String) -> Void = { _ in }
    var joinCourse: (CourseTag) -> Void = { _ in }
    var separateCourse: () -> Void = {}
    /// Measures its standing starts and stops, or stops (#553); `false` when the file could not be
    /// read.
    var measurePerformance: (Bool) async -> Bool = { _ in false }
    /// Reads the sector times and speeds of a session entered before they were kept (#557).
    var readSplits: () async -> Void = {}
    @State private var readingSplits = false
    /// Leaves a lap out for a reason, or counts it again when the reason is `nil` (#554), and reads
    /// the figures again without it; `false` when the file could not be read.
    var markLap: (Int, LapMark.Reason?) async -> Bool = { _, _ in false }
    /// The template the last New Project used; the next one uses it too.
    @AppStorage("logbook.projectTemplate") private var templateName = "Classic Dash"
    /// Settings ▸ Units, observed, so every figure here follows a change at once (#464, #758).
    /// Not `private`: the views are built from other files, and the older Swift of the CodeQL scan
    /// counts a private stored property in the memberwise initializer, making it private (#805).
    var units = AppUnits()
    private var speedUnit: SpeedDisplayUnit { units.speed }

    /// "lap", or "run" for a point-to-point course (#552).
    private var noun: String { entry.isRuns ? "run" : "lap" }

    var body: some View {
        // The buttons under the detail, not over it. As a safe-area inset they lay on top of the
        // scroll view, and what had scrolled beneath them was still there to a click: one aimed at
        // the tyres field landed on Coach… (#681).
        VStack(spacing: 0) {
            detail
            actions
        }
        .task(id: entry.id) {
            guard entry.needsAReading else { return }
            readingSplits = entry.needsSplitReading
            await readSplits()
            readingSplits = false
        }
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.circuitTitle).font(.title3.weight(.semibold))
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                }
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    // What was driven and by whom first, as the day's header has them, in the same
                    // columns as the numbers under them (#453).
                    SessionCarFields(entry: entry, knownCars: knownCars, save: save)
                    SessionConfigurationField(entry: entry, known: knownConfigurations, save: save)
                    if let course = entry.course {
                        SessionCourseField(
                            entry: entry, course: course, otherCourses: otherCourses, rename: renameCourse,
                            join: joinCourse, separate: separateCourse)
                    }
                    row(
                        "Best \(noun)", entry.bestLap.map { TimeParsing.lapTimeString($0) },
                        detail: entry.bestLapNumber.map { "\(noun) \($0)" }, help: LapTerm.best.help(noun: noun),
                        identifier: "logbook.detail.best", termsHelp: true)
                    row(
                        "Optimal \(noun)", entry.optimalLap.map { TimeParsing.lapTimeString($0) },
                        detail: LapCountsMenu.sources(of: entry, noun: noun), help: LapTerm.optimal.help(noun: noun),
                        identifier: "logbook.detail.optimal")
                    // A run's course ends at the finish: there is no rolling lap (#552).
                    if !entry.isRuns {
                        row(
                            "Fastest rolling lap", entry.fastestRollingLap.map { TimeParsing.lapTimeString($0) },
                            help: LapTerm.fastestRolling.help(), identifier: "logbook.detail.rolling")
                    }
                    row(
                        "Top speed", entry.topSpeed.map { speedUnit.text(metersPerSecond: $0) },
                        identifier: "logbook.detail.topSpeed")
                    row(
                        entry.isRuns ? "Runs" : "Laps",
                        "\(entry.completeLapCount) \(entry.isRuns ? "finished" : "complete") of \(entry.laps.count)",
                        identifier: "logbook.detail.laps")
                    row("Personal best here", personalBestText, detail: visits > 1 ? "\(visits) visits" : nil)
                    if let gps = entry.gps { GPSQualityGridRow(measured: gps, units: units.coaching) }
                    if let notRead = entry.gripNotRead(GPSQuality.Options(preferenceText: gpsThresholds)) {
                        GripNotReadRow(reason: notRead)
                    } else if let gripLimit, let use = entry.gripUse(against: gripLimit) {
                        GripGridRow(use: use, limit: gripLimit, farBelow: entry.gripFarBelow(gripLimit))
                    }
                }
                .font(.callout)
                if entry.isRuns, !entry.laps.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Runs").font(.subheadline.weight(.semibold))
                        ForEach(entry.laps, id: \.number) { lap in
                            RunPenaltyRow(entry: entry, lap: lap, save: save)
                        }
                    }
                } else if !entry.laps.isEmpty {
                    SessionLapTable(
                        entry: entry, speedUnit: speedUnit, readingSplits: readingSplits, markLap: markLap)
                }
                SessionPerformanceSection(entry: entry, metric: speedUnit != .mph, measure: measurePerformance)
                if !clips.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Video").font(.subheadline.weight(.semibold))
                        ForEach(clips) { clip in
                            HStack(spacing: 6) {
                                Image(systemName: "video").foregroundStyle(.secondary).accessibilityHidden(true)
                                Text(clip.name)
                                Text(ClipMatcher.describe(clip)).foregroundStyle(.secondary)
                            }
                            .font(.callout)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("logbook.clip.\(clip.name)")
                        }
                    }
                }
                ConditionsEditor(entry: entry, save: save)
                if !entry.projects.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Projects").font(.subheadline.weight(.semibold))
                        ForEach(entry.projects, id: \.path) { link in
                            Button(link.name) {
                                let url = URL(fileURLWithPath: link.path)
                                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) {
                                    _, _, _ in
                                }
                            }
                            .buttonStyle(.link).font(.callout)
                        }
                    }
                }
                if !entry.exports.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Exports").font(.subheadline.weight(.semibold))
                        ForEach(entry.exports, id: \.path) { link in
                            Button(link.name) {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: link.path)])
                            }
                            .buttonStyle(.link).font(.callout)
                        }
                    }
                }
                if !entry.furtherFiles.isEmpty { SessionOtherLoggers(entry: entry, save: save) }
                SelectableText(entry.file.path).font(.caption).foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("logbook.detail")
    }

    /// What can be done with the session. Under the detail rather than at the end of it, so the
    /// buttons are in view however many laps there are, and in a row that wraps, so each keeps its
    /// whole title however narrow the pane is (#448).
    ///
    /// Three buttons and a menu (#681): making a video, being coached and comparing are what a
    /// session is for, and the other six were ten buttons of one weight in four rows. Removing
    /// the session is not among them: it is on the row's right-click menu and in the Session
    /// menu, away from Show in Finder.
    private var actions: some View {
        VStack(alignment: .leading) {
            FlowLayout {
                Menu("New Project") {
                    Button("Blank Project") {
                        templateName = ""
                        newProject(nil)
                    }
                    Section("From a Template") {
                        ForEach(templates(), id: \.name) { template in
                            Button(template.name) {
                                templateName = template.name
                                newProject(template)
                            }
                        }
                    }
                } primaryAction: {
                    newProject(templates().first { $0.name == templateName })
                }
                .fixedSize()
                .help(newProjectHelp)
                .background(SplitButtonName("New Project"))  // the whole had no name for VoiceOver (#791)
                .accessibilityIdentifier("logbook.open")
                Button("Coach…", action: coach)
                    .help("Where this session's laps lost time, with no project needed")
                    .accessibilityIdentifier("logbook.coach")
                Menu("Compare With") {
                    ForEach(comparisons, id: \.entry.id) { choice in
                        Button(choice.title) { compare(choice.entry) }
                    }
                }
                .fixedSize()
                .disabled(comparisons.isEmpty)
                .help("Coach this session against another of the logbook's at this circuit")
                .accessibilityIdentifier("logbook.compareWith")
                moreMenu
            }
        }
        .controlSize(.small)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    /// The rest of what a session can do, by what it is for: into a project, its laps, out to a
    /// file, and where its file is.
    private var moreMenu: some View {
        Menu("More") {
            Button("Add to Current Project", action: addToProject)
                .disabled(!hasProject)
                .help(
                    hasProject
                        ? "Add this session's data file to the project in front"
                        : "Adds this session to the project in front: open or make one first")
            Divider()
            Button("Replay…", action: replay)
                .help("Race this session's laps round the circuit in 3D, with the logbook's other laps here")
            Button("Analyse Laps…", action: analyse)
                .help(
                    "Lay up to four laps over each other: delta-T, speed, any channel, the map and the friction circle")
            Divider()
            Button("Export Telemetry…", action: exportTelemetry)
                .help("Write the session or one lap as CSV, GPX, KML or VBO for another app")
            Button("Export Coaching Debrief…", action: debrief)
                .disabled(clips.isEmpty)
                .help(
                    clips.isEmpty
                        ? "A debrief video needs the session's clip: assign one on its day first"
                        : "A project laid out for a debrief from this session, with the export sheet up")
            Divider()
            Button("Show in Finder") {
                if let url = entry.resolveFile() { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            .help("Show this session's data file in the Finder")
        }
        .fixedSize()
        .help(
            "Add the session to the project in front, replay or analyse its laps, export it, or show its file "
                + "in the Finder"
        )
        .accessibilityIdentifier("logbook.more")
    }

    /// "A new project with this session's data file, 2 clips and the Classic Dash layout; the
    /// arrow offers the other templates, or a blank project".
    private var newProjectHelp: String {
        var parts = ["this session's data file"]
        if !clips.isEmpty { parts.append("\(clips.count) clip\(clips.count == 1 ? "" : "s")") }
        let layout = templateName.isEmpty ? "no layout" : "the \(templateName) layout"
        return "A new project with \(parts.joined(separator: ", ")) and \(layout); "
            + "the arrow offers the other templates, or a blank project"
    }
}

// Outside the type's body, which the session's rows fill.
extension LogbookDetail {
    /// "1:56.88 · lap 4 · 23 Aug 2026 · Miata", or "this session" when it is the one.
    private var personalBestText: String? {
        guard let personalBest else { return nil }
        var parts = [TimeParsing.lapTimeString(personalBest.seconds)]
        if personalBest.entryID == entry.id {
            parts.append("this session")
        } else {
            if let lap = personalBest.lapNumber { parts.append("lap \(lap)") }
            if let date = personalBest.date { parts.append(date.formatted(date: .abbreviated, time: .omitted)) }
            if !personalBest.car.isEmpty { parts.append(personalBest.car) }
        }
        return parts.joined(separator: " · ")
    }

    private var subtitle: String {
        let parts: [String?] = [
            numberOnDay.map { "Session \($0.number) of \($0.of)" },
            // The row's date, and the day's for a session whose file gave none (#790).
            entry.shownWhen.map { $0.date.formatted(date: .long, time: $0.hasTime ? .shortened : .omitted) },
            entry.car.isEmpty ? nil : entry.car,
            entry.driver.isEmpty ? nil : entry.driver,
        ]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    /// `help` is the label's help tag: what a term such as *Optimal lap* means. `termsHelp` ends the
    /// row with the guide's help button for the best, optimal and rolling laps (#761).
    @ViewBuilder private func row(
        _ label: String, _ value: String?, detail: String? = nil, help: String? = nil, identifier: String = "",
        termsHelp: Bool = false
    ) -> some View {
        if let value {
            GridRow {
                Text(label).foregroundStyle(.secondary).help(help ?? "")
                HStack(spacing: 6) {
                    Text(value).monospacedDigit().accessibilityIdentifier(identifier)
                    if let detail {
                        Text(detail).foregroundStyle(.secondary)
                            .accessibilityIdentifier(identifier.isEmpty ? "" : identifier + ".detail")
                    }
                    if termsHelp { LapTermsHelpButton(noun: noun) }
                }
            }
        }
    }
}
