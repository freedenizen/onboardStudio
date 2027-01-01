import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The session **Start/Finish and Sectors…** is open on (#934).
struct StartFinishRequest: Identifiable {
    let entry: LogbookEntry
    /// Chosen already, from the circuit's card; else the sheet opens on what times the session.
    var choosing: SessionTiming.Source?
    var id: UUID { entry.id }
}

/// What times one session's laps (#934): the file's laps, the circuit's line, or a line of the session's own,
/// placed here on a map of the drive. What the session would have is worked out as the line moves, and said
/// before Done; Done reads the file again and is one step of the Logbook's Undo. The circuit's line is moved here
/// too, and with it the circuit's other sessions: what that does is said as well (`CircuitReach`).
struct StartFinishSheet: View {
    let request: StartFinishRequest
    /// The session's file and what there is to time it by; `nil` when it cannot be read.
    let load: () async -> SessionTimingBasis?
    /// Times the session, where it is timed another way, and changes the circuit; says why when it could not.
    let save: (SessionTiming?, CircuitChange?, _ name: String) async -> TimingProblem?
    /// Times the session in runs between two lines (#1021); says why when it could not.
    let saveRuns: (RunLines, _ name: String) async -> TimingProblem?
    /// The circuit with the line and sectors given to it here, and what that does; `nil` where the app knows no circuit.
    var circuitChange: (StartFinishEditor.CircuitEdit, _ configuration: String?, CircuitReach?) -> CircuitChange? = {
        _, _, _ in nil
    }
    var reach: (CircuitChange, SessionTimingBasis) async -> CircuitReach
    /// The Logbook's clips of the session.
    var clips: () -> [ClipRecord] = { [] }
    /// Sessions being looked at for what timed them, before the others can be counted.
    var looking: () -> Int = { 0 }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager

    @State private var phase = Phase.reading
    @State var editor: StartFinishEditor?
    @State var basis: SessionTimingBasis?
    @State var trace: StartFinishTrace?
    @State var preview: TimingPreview?
    /// What the circuit's line and sectors as they are do to the other sessions; Done waits for it.
    @State var reached: CircuitReach?
    /// What `preview` was worked out for: Done waits for that of the line as it is.
    @State private var previewed: Wanted?
    /// The moment the Position slider is at, in the file's time.
    @State var position = 0.0
    /// The stretch the slider goes along: the best lap as the session is, else the whole drive.
    @State var stretch = 0.0...1.0
    /// What the session's clip shows of the place touched last.
    @State var picture = LinePicture()
    @State var pictured = PicturedPlace.dot
    /// `stretch` is a lap.
    @State var isLapShown = false
    @State var problem: String?
    @State private var isSuggesting = false
    /// Done was pressed, and what is typed is being taken and counted first.
    @State var isFinishing = false
    @State var isSaving = false
    @State private var showsPosition = false
    /// In runs, of the start and of the finish.
    @State var showsPositionOf: Set<StartFinishEditor.Selection> = []
    /// The start and the finish the driving suggests (#1021); `nil` where no run sets off from a standstill.
    @State var suggestedRuns: (lines: RunLines, summary: String)?
    @State private var zoom = 1.0
    @State var typing = FieldTyping()
    @State private var previewer = TimingPreviewer()
    @FocusState private var mapFocused: Bool
    var units = AppUnits()

    enum Phase { case reading, unreadable, noPosition, ready }

    /// What the form needs with everything in it but the line's own numbers, so that it scrolls only for those:
    /// 373 points where the circuit's line is another now. It leaves the sheet, with two lines on how to go about
    /// it and two at its foot, within a Logbook at its default 1000 × 620 under its toolbar.
    static let contentHeight: CGFloat = 376

    var entry: LogbookEntry { request.entry }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Start/Finish and Sectors").font(.title2)
                HelpLink { HelpLinks.openGuide(at: .startFinish) }
                    .controlSize(.small)
                    .help("What times a session's laps, in the user guide")
                    .accessibilityLabel("Help on Start/Finish and Sectors")
                    .accessibilityIdentifier("startFinish.help")
                if let editor, phase == .ready {
                    Spacer()
                    lapsOrRuns(editor)
                }
            }
            Text(explanation).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            content
            HStack {
                if phase == .ready {
                    VStack(alignment: .leading, spacing: 4) {
                        if let problem { Text(problem).accessibilityIdentifier("startFinish.problem") }
                        Text(outcome).accessibilityIdentifier("startFinish.outcome")
                        if let others { Text(others).accessibilityIdentifier("startFinish.others") }
                        if let behind = editor?.whereLineIsNow {
                            Text(behind).accessibilityIdentifier("startFinish.whereLineIsNow")
                        }
                    }
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if isSaving {
                    ProgressView().controlSize(.small).accessibilityLabel(
                        editor?.isInRuns == true ? "Timing the session's runs" : "Timing the session's laps")
                }
                Button("Cancel", role: .cancel) { close() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isSaving)
                    .accessibilityIdentifier("startFinish.cancel")
                Button("Done", action: finish).keyboardShortcut(.defaultAction)
                    .disabled(!canCommit)
                    .accessibilityIdentifier("startFinish.done")
            }
        }
        .padding(20)
        .frame(width: 860)
        .task { await read() }
        .task(id: wanted) { await work() }
        .task(id: editor?.circuitEdit) { await count() }
        // What went wrong was with the line as it was.
        .onChange(of: wanted) { problem = nil }
        .onChange(of: editor?.isInRuns) { old, _ in
            guard old != nil, phase == .ready else { return }
            Task {
                await setStretch()
                await openClips()
            }
        }
        .onChange(of: marks) { old, new in follow(from: old, to: new) }
        .onChange(of: ClipLineUps.shared.finished[entry.id]) { Task { await openClips() } }
        .environment(typing)
        .onDisappear {
            editor?.close()
            picture.close()
        }
        .interactiveDismissDisabled(isSaving)
    }

    /// What the session is timed in, before the sheet has read it.
    private var lapsOrRuns: String { entry.isRuns ? "runs" : "laps" }

    private var explanation: String {
        let when = entry.date.map { ", \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
        if phase == .ready, editor?.isInRuns == true {
            return "What times the runs of \(entry.circuitTitle)\(when). Click the track to place the start, then the "
                + "finish. Drag a line to move it, or an end to turn it. The arrow keys move the one last clicked a "
                + "metre, or ten with Shift, and Space goes to the other."
        }
        guard phase == .ready else {
            return "What times the \(lapsOrRuns) of \(entry.circuitTitle)\(when)."
        }
        guard editor?.clickAddsGate != true else {
            return "What times the laps of \(entry.circuitTitle)\(when). Click the track to add a gate. Drag a gate or "
                + "the start/finish line to move it, or an end to turn it. The arrow keys move the one last clicked, "
                + "and Space goes to the next."
        }
        return "What times the laps of \(entry.circuitTitle)\(when). Click the track to place a start/finish line, "
            + "drag it to move it, and drag an end to turn it. From the keyboard, the arrow keys move it a metre, or "
            + "ten with Shift."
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
                        + "what times its \(lapsOrRuns). The Logbook keeps the \(lapsOrRuns) it has.")
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .noPosition:
            ContentUnavailableView(
                "No Position in This Session", systemImage: "location.slash",
                description: Text(
                    "There is no map to place a line on, so the session "
                        + (entry.isRuns ? "keeps the runs it has." : "has the laps its file has.")
                        + " If the file does have a position, Map Attributes… in the Session menu says which columns "
                        + "it is read from.")
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .ready:
            if let editor, let trace { ready(editor, trace) }
        }
    }

    // MARK: - The map and the form

    private func ready(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        HStack(alignment: .top, spacing: 12) {
            StartFinishPlace(
                map: StartFinishMap(
                    editor: editor, trace: trace, preview: preview ?? TimingPreview(), position: position,
                    zoom: $zoom, isFocused: $mapFocused),
                controls: PositionControls(
                    editor: editor, trace: trace, preview: preview, position: $position, stretch: stretch,
                    units: units, picture: picture),
                picture: picture, lineUp: lineUpProgress)
            form(editor, trace).frame(width: 330)
        }
        .frame(height: Self.contentHeight)
        .disabled(isSaving)
    }

    private func form(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        Form {
            if editor.isInRuns {
                runsSections(editor, trace)
            } else {
                lapsSections(editor, trace)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func lapsSections(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        Section {
            Picker(selection: choice(of: editor)) {
                ForEach(SessionTiming.Source.allCases.filter(editor.canChoose), id: \.self) { source in
                    Text(SessionTiming.title(of: source)).tag(SessionTiming.Source?.some(source))
                }
            } label: {
                Text("Laps timed by")
                if !editor.hasFileLaps { Text("The file has no laps of its own.") }
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier("startFinish.choice")
            if let other = editor.otherLine, editor.offersLineNow { otherLine(other, editor) }
            circuitRows(editor)
            Button("Suggest from the Data") { suggest(editor) }
                .disabled(isSuggesting)
                .help("Places a line where the car's laps come out most alike")
                .accessibilityIdentifier("startFinish.suggest")
        }
        sectorsSection(editor, trace)
        if let line = editor.line {
            DisclosureGroup(isExpanded: $showsPosition) {
                fields(editor, trace, line: line, of: .line)
            } label: {
                Text("Position").accessibilityIdentifier("startFinish.fields")
            }
        }
    }

    func note(_ words: String) -> some View {
        Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// The session is timed by the line the circuit had then: said, and the one it has now offered.
    private func otherLine(_ other: StartFinishEditor.OtherLine, _ editor: StartFinishEditor) -> some View {
        Toggle(isOn: Binding(get: { editor.takesLineNow }, set: { editor.takeLineNow($0) })) {
            Text("Use the circuit's line as it is now")
            Text(other.words)
        }
        .accessibilityIdentifier("startFinish.lineNow")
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

// MARK: - What Done does

extension StartFinishSheet {
    private var hadLaps: TimedLaps { TimedLaps(of: entry) }

    /// Before Done, what it will do.
    private var outcome: String {
        guard let editor else { return "" }
        guard !editor.isInRuns else { return runsOutcome(editor) }
        guard editor.changesTiming || editor.changedSectors == nil else { return splitWords(laps: hadLaps) }
        if editor.choice != .file, editor.choice != nil, editor.line == nil {
            return "Click the track to place a start/finish line."
        }
        guard editor.hasChanged else {
            guard !hadLaps.isEmpty else {
                return editor.choice == nil
                    ? "Choose what times this session's laps." : "This session stays as it is, with no whole laps."
            }
            return "This session's laps stay as they are: \(hadLaps.words)."
        }
        guard editor.choice != nil else { return "Choose what times this session's laps." }
        guard let preview, previewed == wanted else { return "Counting the laps…" }
        guard !preview.laps.isEmpty else {
            return "The car does not come round to this line twice, so there would be no whole laps."
        }
        let laps = "This session: \(SessionTimes(of: entry).words(changingTo: preview.times))"
        let words = editor.changedSectors == nil ? laps + "." : "\(laps), \(splitInto(preview))."
        // What the driver gave its runs says nothing of laps.
        return [words, entry.penalties.wordsOnceLost].compactMap(\.self).joined(separator: " ")
    }

    private var canCommit: Bool {
        guard phase == .ready, !isSaving, !isFinishing, let editor else { return false }
        // What is typed is taken first, and may be what makes the line one the car crosses.
        guard editor.hasChanged, !typing.isTyping else { return true }
        guard editor.changesTiming else { return isCounted }
        guard !editor.isInRuns else { return isCounted && givesAFinishedRun }
        return editor.result != nil && isCounted && preview?.laps.isEmpty == false
    }

    /// Done: a value still being typed is taken and its laps counted, and then the session is timed.
    private func finish() {
        guard canCommit, let editor else { return }
        isFinishing = true
        Task {
            await typing.settle()
            while !editor.isClosed, editor.hasChanged, !isCounted {
                try? await Task.sleep(for: .milliseconds(10))
            }
            isFinishing = false
            if !editor.isClosed { commit() }
        }
    }

    private func commit() {
        guard canCommit, let editor else { return }
        guard editor.hasChanged else { return close() }
        let timing = editor.changesTiming ? editor.result : nil
        let name = editor.editName
        if let lines = editor.runLines { return commit { await saveRuns(lines, name) } }
        let change = editor.circuitEdit.flatMap { circuitChange($0, editor.movedConfiguration, reached) }
        guard timing != nil || change != nil else { return }
        commit { await save(timing, change, name) }
    }

    private func commit(_ save: @escaping () async -> TimingProblem?) {
        isSaving = true
        problem = nil
        Task {
            let failed = await save()
            isSaving = false
            if let failed { problem = failed.words } else { close() }
        }
    }

    private func close() {
        editor?.close()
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
        var sectors: SectorSpec?
        var isInRuns = false
        var finish: LapLineSpec?
    }

    fileprivate var wanted: Wanted {
        Wanted(
            isReady: phase == .ready, line: editor?.line, choice: editor?.choice, sectors: editor?.sectors,
            isInRuns: editor?.isInRuns == true, finish: editor?.mark(.finish))
    }

    private func read() async {
        guard let basis = await load() else {
            phase = .unreadable
            return
        }
        let (trace, suggested) = await Task.detached {
            () -> (StartFinishTrace?, (lines: RunLines, summary: String)?) in
            basis.hasPosition ? (StartFinishTrace(of: basis.file), RunLines.suggested(in: basis.file)) : (nil, nil)
        }.value
        guard let trace, let drive = trace.session.timeRange, drive.upperBound > drive.lowerBound else {
            phase = .noPosition
            return
        }
        let editor = StartFinishEditor(
            timing: basis.timing, hasFileLaps: basis.hasFileLaps, circuit: basis.circuit, sectors: basis.sectors,
            configuration: entry.configuration, knowsCircuit: knowsCircuit, choosing: request.choosing,
            runs: basis.runLines, fileRuns: entry.isUntimed ? basis.fileRunLines : nil)
        editor.undoManager = undoManager
        (self.basis, self.trace, self.editor, suggestedRuns) = (basis, trace, editor, suggested)
        await setStretch()
        await openClips(patience: .seconds(2))
        phase = .ready
        mapFocused = true
    }

    /// Whether the laps of the line as it is now are counted, and the sessions it reaches with it.
    var isCounted: Bool { previewed == wanted && isReachKnown }

    /// Works out the laps of the line as it is now; one dragged on meanwhile cancels this.
    private func work() async {
        guard let editor, let basis else { return }
        guard !editor.isInRuns else {
            let (wanted, lines) = (wanted, editor.runLines)
            let made =
                if let lines { await previewer.preview(of: basis.file, between: lines, for: entry) } else {
                    TimingPreview?.some(TimingPreview())
                }
            if let made, !Task.isCancelled { (preview, previewed) = (made, wanted) }
            return
        }
        let (wanted, line, marks, sectors) = (wanted, editor.line, entry.lapMarks, editor.sectors)
        guard line != nil || editor.choice == .file else {
            // Nothing chosen: the laps it has.
            (preview, previewed) = (TimingPreview(laps: editor.choice == nil ? hadLaps : TimedLaps()), wanted)
            return
        }
        let made = await previewer.preview(of: basis.file, line: line, sectors: sectors, marks: marks)
        if let made, !Task.isCancelled { (preview, previewed) = (made, wanted) }
    }

    private func suggest(_ editor: StartFinishEditor) {
        guard let file = basis?.file else { return }
        isSuggesting = true
        problem = nil
        Task {
            // Typed before this was pressed, and still in its field: taken first, so it is not what makes it late.
            await typing.settle()
            let asked = editor.changes
            let found = await Task.detached(priority: .userInitiated) { StartFinishFinder.suggest(in: file) }.value
            isSuggesting = false
            // Late: a line was placed or a number typed meanwhile, or Done or Cancel pressed.
            guard !editor.isLate(asked: asked, isTyping: typing.isTyping), !isSaving, !isFinishing else { return }
            guard let found else {
                problem = "Nothing in this session looks like a lap, so there is no line to suggest."
                return
            }
            editor.placeSuggested(LapLineSpec(suggested: found.line), asked: asked, isTyping: typing.isTyping)
        }
    }
}
