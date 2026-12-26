import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The session **Start/Finish and Sectors…** is open on (#934).
struct StartFinishRequest: Identifiable {
    let entry: LogbookEntry
    var id: UUID { entry.id }
}

/// What times one session's laps (#934): the file's laps, the circuit's line, or a line of the session's own,
/// placed here on a map of the drive. What the session would have is worked out as the line moves, and said
/// before Done; Done reads the file again and is one step of the Logbook's Undo.
struct StartFinishSheet: View {
    let request: StartFinishRequest
    /// The session's file and what there is to time it by; `nil` when it cannot be read.
    let load: () async -> SessionTimingBasis?
    /// Times the session, and says why when it could not.
    let save: (SessionTiming, _ name: String) async -> LogbookModel.TimingProblem?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager

    @State private var phase = Phase.reading
    @State private var editor: StartFinishEditor?
    @State private var basis: SessionTimingBasis?
    @State private var trace: StartFinishTrace?
    @State private var preview: TimingPreview?
    /// What `preview` was worked out for: Done waits for that of the line as it is.
    @State private var previewed: Wanted?
    /// The moment the Position slider is at, in the file's time.
    @State private var position = 0.0
    /// The stretch the slider goes along: the best lap as the session is, else the whole drive.
    @State private var stretch = 0.0...1.0
    @State private var problem: String?
    @State private var isSuggesting = false
    @State private var isSaving = false
    @State private var showsPosition = false
    @State private var zoom = 1.0
    @FocusState private var mapFocused: Bool
    var units = AppUnits()

    enum Phase { case reading, unreadable, noPosition, ready }

    /// As much as lets the sheet fit a Logbook at its default 1000 × 620 under its toolbar, as Track Edges…'s.
    static let contentHeight: CGFloat = 300

    private var entry: LogbookEntry { request.entry }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Start/Finish and Sectors").font(.title2)
                HelpLink { HelpLinks.openGuide(at: .startFinish) }
                    .controlSize(.small)
                    .help("What times a session's laps, in the user guide")
                    .accessibilityLabel("Help on Start/Finish and Sectors")
                    .accessibilityIdentifier("startFinish.help")
            }
            Text(explanation).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            content
            HStack {
                if phase == .ready {
                    Text(outcome).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("startFinish.outcome")
                }
                Spacer()
                if isSaving {
                    ProgressView().controlSize(.small).accessibilityLabel("Timing the session's laps")
                }
                Button("Cancel", role: .cancel) { close() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isSaving)
                    .accessibilityIdentifier("startFinish.cancel")
                Button("Done", action: commit).keyboardShortcut(.defaultAction)
                    .disabled(!canCommit)
                    .accessibilityIdentifier("startFinish.done")
            }
        }
        .padding(20)
        .frame(width: 860)
        .task { await read() }
        .task(id: wanted) { await work() }
        .onDisappear { editor?.forgetUndo() }
        .interactiveDismissDisabled(isSaving)
    }

    private var explanation: String {
        let when = entry.date.map { ", \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
        guard phase == .ready else { return "What times the laps of \(entry.circuitTitle)\(when)." }
        return "What times the laps of \(entry.circuitTitle)\(when). Click the track to place a line for this "
            + "session alone, drag it to move it, and drag an end to turn it. From the keyboard, the arrow keys move "
            + "it a metre, or ten with Shift."
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .reading:
            ProgressView("Reading the session…").frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .unreadable:
            ContentUnavailableView(
                "The Session Cannot Be Read", systemImage: "doc.questionmark",
                description: Text(
                    "Its data file is not where the Logbook has it. Put it back, or add the session again, to change "
                        + "what times its laps. The Logbook keeps the laps it has.")
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .noPosition:
            ContentUnavailableView(
                "No Position in This Session", systemImage: "location.slash",
                description: Text(
                    "There is no map to place a line on, so the session has the laps its file has. If the file does "
                        + "have a position, Map Attributes… in the Session menu says which columns it is read from.")
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .ready:
            if let editor, let trace { ready(editor, trace) }
        }
    }

    // MARK: - The map and the form

    private func ready(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                StartFinishMap(
                    editor: editor, trace: trace, preview: preview ?? TimingPreview(), position: position,
                    zoom: $zoom, isFocused: $mapFocused)
                positionRow(editor, trace)
            }
            form(editor, trace).frame(width: 330)
        }
        .frame(height: Self.contentHeight)
        .disabled(isSaving)
    }

    private func positionRow(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        HStack(spacing: 8) {
            Slider(value: $position, in: stretch) { Text("Position") }
                .labelsHidden()
                .help("Moves the dot along the drive")
                .accessibilityLabel("Position")
                .accessibilityValue(positionWords(trace))
                .accessibilityIdentifier("startFinish.position")
            Text(positionWords(trace)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 120, alignment: .leading)
            Button("Place Start/Finish Here") {
                if let line = trace.line(at: position) { editor.place(line) }
            }
            .help("Puts the line at the dot, across the way the car was going")
            .accessibilityIdentifier("startFinish.placeHere")
        }
    }

    /// "0:42.30 · 143 km/h": into the lap or the drive, and how fast.
    private func positionWords(_ trace: StartFinishTrace) -> String {
        let time = TimeParsing.lapTimeString(max(0, position - stretch.lowerBound))
        let speed = trace.session[.speed]?.value(at: position).map { units.speed.text(metersPerSecond: $0) }
        return [time, speed].compactMap(\.self).joined(separator: " · ")
    }

    private func form(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        Form {
            Section {
                Picker("Laps timed by", selection: choice(of: editor)) {
                    ForEach(SessionTiming.Source.allCases.filter(editor.canChoose), id: \.self) { source in
                        Text(SessionTiming.title(of: source)).tag(SessionTiming.Source?.some(source))
                    }
                }
                .pickerStyle(.radioGroup)
                .accessibilityIdentifier("startFinish.choice")
                if let missing = missing(editor) { note(missing) }
                Button("Suggest from the Data") { suggest(editor) }
                    .disabled(isSuggesting)
                    .help("Places a line where the car's laps come out most alike")
                    .accessibilityIdentifier("startFinish.suggest")
                LabeledContent("Laps") {
                    Text(preview?.laps.words ?? "…").accessibilityIdentifier("startFinish.laps")
                }
                if let problem { note(problem).accessibilityIdentifier("startFinish.problem") }
            }
            Section {
                LabeledContent("Sectors") {
                    Text(basis?.sectors.words ?? "").accessibilityIdentifier("startFinish.sectors")
                }
                note(sectorsNote)
            }
            if let line = editor.line {
                DisclosureGroup("Position", isExpanded: $showsPosition) { fields(editor, trace, line: line) }
                    .accessibilityIdentifier("startFinish.fields")
            }
        }
        .formStyle(.grouped)
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var sectorsNote: String {
        entry.circuitID == nil
            ? "The app does not know this circuit, so there are no sectors kept for it."
            : "The circuit's, as every session there has them when its laps are timed."
    }

    /// Why a choice is not there.
    private func missing(_ editor: StartFinishEditor) -> String? {
        var words: [String] = []
        if !editor.hasFileLaps { words.append("The file has no laps of its own.") }
        if entry.circuitID == nil {
            words.append("The app does not know this circuit, so a line is this session's alone.")
        } else if editor.circuitLine == nil {
            words.append("No start/finish line is kept for this circuit.")
        }
        if editor.circuitLineHasMoved { words.append("The circuit's line has moved since it timed this session.") }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    private func choice(of editor: StartFinishEditor) -> Binding<SessionTiming.Source?> {
        Binding(
            get: { editor.choice },
            set: { choice in
                guard let choice else { return }
                // A line begins where the dot is, when there is none in force to begin from.
                editor.choose(choice, proposed: trace?.line(at: position))
            })
    }

}

// MARK: - The line, typed

extension StartFinishSheet {
    @ViewBuilder private func fields(
        _ editor: StartFinishEditor, _ trace: StartFinishTrace, line: LapLineSpec
    ) -> some View {
        NumberField(
            "Latitude", value: field(editor, line, \.latitude), fractionDigits: 6...6, step: 0.00001, range: -90...90)
        NumberField(
            "Longitude", value: field(editor, line, \.longitude), fractionDigits: 6...6, step: 0.00001,
            range: -180...180)
        NumberField("Heading, degrees", value: heading(editor, trace, line), fractionDigits: 0...0, range: 0...360)
            .help("The way the car goes across the line, clockwise from north")
        NumberField(
            "Half width, metres", value: field(editor, line, \.halfWidthMeters), fractionDigits: 0...1, range: 1...500
        )
        .help("How far to either side of the line's middle the car may cross it")
        NumberField(
            "Heading tolerance, degrees", value: field(editor, line, \.headingToleranceDegrees),
            fractionDigits: 0...0, range: 5...180
        )
        .help("How far off the heading the car may cross the line and be counted")
        Stepper(
            "Ignore first crossings: \(line.ignoreFirstCrossings)",
            value: Binding(
                get: { line.ignoreFirstCrossings },
                set: { count in edit(editor, line) { $0.ignoreFirstCrossings = max(0, count) } }), in: 0...10
        )
        .help("Crossings before the first lap that counts, such as a warm-up lap's")
        note("Any change here gives the session a line of its own.")
    }

    private func field(
        _ editor: StartFinishEditor, _ line: LapLineSpec, _ keyPath: WritableKeyPath<LapLineSpec, Double>
    ) -> Binding<Double> {
        Binding(
            get: { line[keyPath: keyPath] }, set: { value in edit(editor, line) { $0[keyPath: keyPath] = value } })
    }

    /// The heading it has, or the way the track runs there when it has none.
    private func heading(
        _ editor: StartFinishEditor, _ trace: StartFinishTrace, _ line: LapLineSpec
    ) -> Binding<Double> {
        Binding(
            get: { line.headingDegrees ?? trace.heading(of: line) },
            set: { value in edit(editor, line) { $0.headingDegrees = value } })
    }

    private func edit(_ editor: StartFinishEditor, _ line: LapLineSpec, _ change: (inout LapLineSpec) -> Void) {
        var changed = line
        change(&changed)
        if changed != line { editor.set(changed, name: "Change Start/Finish") }
    }

}

// MARK: - What Done does

extension StartFinishSheet {
    private var hadLaps: TimedLaps { TimedLaps(of: entry) }

    /// Before Done, what it will do.
    private var outcome: String {
        guard let editor else { return "" }
        guard editor.result != nil else { return "Click the track to place a start/finish line." }
        guard editor.hasChanged else { return "This session's laps stay as they are." }
        guard let preview, previewed == wanted else { return "Counting the laps…" }
        guard !preview.laps.isEmpty else {
            return "The car does not come round to this line twice, so there would be no whole laps."
        }
        return "This session: \(hadLaps.words(changingTo: preview.laps))."
    }

    private var canCommit: Bool {
        guard phase == .ready, !isSaving, let editor, editor.result != nil else { return false }
        guard editor.hasChanged else { return true }
        return previewed == wanted && preview?.laps.isEmpty == false
    }

    private func commit() {
        guard canCommit, let editor, let timing = editor.result else { return }
        guard editor.hasChanged else { return close() }
        let name = editor.editName
        isSaving = true
        problem = nil
        Task {
            let failed = await save(timing, name)
            isSaving = false
            if let failed { problem = failed.words } else { close() }
        }
    }

    private func close() {
        editor?.forgetUndo()
        dismiss()
    }
}

// MARK: - Reading the session, and what a line makes of it

extension StartFinishSheet {
    /// What the preview is of.
    fileprivate struct Wanted: Equatable {
        var isReady: Bool
        var line: LapLineSpec?
        var choice: SessionTiming.Source?
    }

    private var wanted: Wanted {
        Wanted(isReady: phase == .ready, line: editor?.line, choice: editor?.choice)
    }

    private func read() async {
        guard let basis = await load() else {
            phase = .unreadable
            return
        }
        let trace = await Task.detached { basis.hasPosition ? StartFinishTrace(of: basis.file) : nil }.value
        guard let trace, let drive = trace.session.timeRange, drive.upperBound > drive.lowerBound else {
            phase = .noPosition
            return
        }
        let best = LapDeltas.sessionBest(in: basis.session)
        stretch = best.flatMap { lap in lap.end.flatMap { $0 > lap.start ? lap.start...$0 : nil } } ?? drive
        position = stretch.lowerBound
        let editor = StartFinishEditor(
            timing: basis.timing, hasFileLaps: basis.hasFileLaps, circuit: basis.circuit, sectors: basis.sectors)
        editor.undoManager = undoManager
        (self.basis, self.trace, self.editor) = (basis, trace, editor)
        phase = .ready
        mapFocused = true
    }

    /// Works out the laps of the line as it is now; one dragged on meanwhile cancels this.
    private func work() async {
        guard let editor, let basis else { return }
        let (wanted, line, marks, sectors) = (wanted, editor.line, entry.lapMarks, basis.sectors)
        guard line != nil || editor.choice == .file else {
            (preview, previewed) = (TimingPreview(), wanted)
            return
        }
        let made = await Task.detached(priority: .userInitiated) {
            TimingPreview(of: basis.file, line: line, sectors: sectors, marks: marks)
        }.value
        if !Task.isCancelled { (preview, previewed) = (made, wanted) }
    }

    private func suggest(_ editor: StartFinishEditor) {
        guard let file = basis?.file else { return }
        isSuggesting = true
        problem = nil
        Task {
            let found = await Task.detached(priority: .userInitiated) { StartFinishFinder.suggest(in: file) }.value
            isSuggesting = false
            guard let found else {
                problem = "Nothing in this session looks like a lap, so there is no line to suggest."
                return
            }
            editor.place(LapLineSpec(suggested: found.line), name: "Suggest Start/Finish")
        }
    }
}

// MARK: - The session's row and the way in

/// *Laps timed by*, in a session's detail (#934): what timed the laps under it, spelt out, and the way to change
/// it. Belongs inside a `Grid`: its body is one row.
struct SessionTimingRow: View {
    let entry: LogbookEntry
    private var model = LogbookModel.shared

    init(entry: LogbookEntry) { self.entry = entry }

    var body: some View {
        // Runs have a start and a finish of their own (#552).
        if !entry.isRuns {
            GridRow(alignment: .firstTextBaseline) {
                Text("Laps timed by").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    if model.retiming.contains(entry.id) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Timing the laps…")
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        Text(words).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("logbook.detail.timing")
                    }
                    Button(StartFinishRequest.title) { model.startFinish = StartFinishRequest(entry: entry) }
                        .buttonStyle(.link)
                        .help("Say what times this session's laps, and place a start/finish line for it")
                        .accessibilityIdentifier("logbook.detail.startFinish")
                }
            }
            .task(id: entry.id) { await model.lookForTiming(of: entry.id) }
        }
    }

    private var words: String {
        if let timing = entry.lapTiming { return timing.words(circuit: entry.title) }
        if entry.laps.isEmpty { return "Nothing yet" }
        // Its file is not there, or no line there is now gives its laps.
        return "Not known: an earlier version did not note it"
    }
}

extension StartFinishRequest {
    /// What it is called in the menus and on the session.
    static let title = "Start/Finish and Sectors…"
}

extension LogbookWindow {
    func startFinishSheet(_ request: StartFinishRequest) -> some View {
        StartFinishSheet(
            request: request, load: { await model.timingBasis(of: request.id) },
            save: { timing, name in
                await model.retime(request.id, by: timing, name: name, undo: undoManager)
            })
    }
}
