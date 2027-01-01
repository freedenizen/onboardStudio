import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - A circuit's start/finish line, moved from one of its sessions (#934)

/// Why a session was not timed another way.
typealias TimingProblem = CircuitRetimer.Problem

extension CircuitRetimer.Problem {
    var words: String {
        switch self {
        case .fileNotRead: LapsUnavailable.fileNotRead.words
        case .noLaps: "That gives the session no whole laps, so its laps are as they were."
        case .noRuns: "No run goes from that start to that finish, so the session is as it was."
        case .overtaken: "The session was changed while its file was read, so its laps are as they were. Try again."
        case .notSaved: "The Logbook could not be written, so the session's laps are as they were."
        case .notKept(let what): "The circuit's \(what) could not be saved, so everything is as it was."
        case .lapsNotPutBack:
            "The circuit's line could not be saved, nor the session's laps put back: they are by the line placed here. "
                + "Undo in the Edit menu puts them back."
        }
    }
}

extension LogbookModel {
    func makeCircuitRetimer() -> CircuitRetimer {
        CircuitRetimer(
            writer: figureWriter, logbook: { AppLogbook.shared }, mappings: { [unowned self] in mappings },
            tracks: { TrackLibrary.app },
            wrote: { [unowned self] in retimed($0) },
            turnsChanged: { [unowned self] ids in
                for id in ids { sessions[id] = nil }
                Task { await readCorners(of: ids) }
            },
            rested: { [unowned self] in reload() })
    }

    /// The window's Undo, which has what a video changed while there was no window too.
    func takeUndo(_ undo: UndoManager?) {
        windowUndo = undo
        undo.map(circuitRetimer.giveUndo)
        undo.map(giveLineUps)
        undo.map(giveMarks)
    }

    /// Shows the sessions as they were just written, and has what was made of them made again.
    private func retimed(_ ids: Set<UUID>) {
        for id in ids {
            // After Undo, what timed it may have to be found out again.
            timingSearch[id] = nil
            if let entry = AppLogbook.shared.entry(id: id) { replaceEntry(with: entry) }
        }
        dropReadings()
    }

    /// The circuit's line of `entry` moved to `line`, for `configuration`, with the turns that `reach` found to be
    /// pinned; `nil` at a place the app does not know.
    func circuitChange(
        of entry: LogbookEntry, to edit: StartFinishEditor.CircuitEdit, configuration: String?,
        reach: CircuitReach? = nil
    ) -> CircuitChange? {
        guard let circuit = entry.circuitID.flatMap(CircuitCatalog.circuit(id:)) else { return nil }
        func fresh(_ configuration: String?) -> TrackDefinition {
            TrackDefinition(
                circuitID: circuit.id, configuration: configuration, name: circuit.name, latitude: circuit.latitude,
                longitude: circuit.longitude)
        }
        return CircuitChange(
            key: CircuitKey.make(circuit.id, configuration: configuration),
            title: CircuitKey.title(entry.title, configuration: configuration), line: edit.line, sectors: edit.sectors,
            pinned: (reach?.pins ?? [:]).map { key, pins in
                .init(key: key, turns: pins.names, fresh: fresh(CircuitKey.configuration(of: key)))
            }, fresh: fresh(configuration))
    }

    /// What `change` does beside timing the session it is made from: which others it reaches, and the turns it would
    /// have counted another way under a goal or the plan, of its configuration and of those that go by its line.
    func reach(of change: CircuitChange, from id: UUID, basis: SessionTimingBasis) async -> CircuitReach {
        let (retiming, missing) = await circuitRetimer.reach(of: change, besides: id)
        var reach = CircuitReach(
            edit: .init(line: change.line, sectors: change.sectors), words: retiming.words(missing: missing),
            key: change.key)
        guard let line = change.line else { return reach }
        let kept = TurnPins.Kept(
            definition: TrackLibrary.app.definition(id: change.key), key: change.key, goals: goals,
            plan: plans[change.key])
        reach.pins = await circuitRetimer.pins(moving: change.key, to: line, goals: goals) { plans[$0] }
        if let kept {
            reach.pins[change.key] =
                await Task.detached(priority: .userInitiated) {
                    TurnPins(kept, before: basis.session, after: basis.file.timed(by: line))
                }.value
        }
        return reach
    }

    /// Changes the circuit, with the session it was changed from timed first where that is timed another way; the
    /// others follow in the background.
    func make(
        _ change: CircuitChange, from id: UUID, by timing: SessionTiming?, name: String, undo: UndoManager?
    ) async -> TimingProblem? {
        await circuitRetimer.make(change, timing: id, by: timing, name: name, undo: undo)
    }
}

/// What changing a circuit's line or sectors does to its other sessions and its turns, said before Done.
struct CircuitReach: Equatable {
    /// What it was worked out for.
    var edit: StartFinishEditor.CircuitEdit
    var words: String
    /// The circuit's key, of the configuration it is moved for.
    var key: String
    /// The turns to be pinned, by whose they are.
    var pins: [String: TurnPins] = [:]

    /// What is said of them, those of the line's own configuration first.
    var pinWords: [String] {
        [pins[key]?.words].compactMap(\.self)
            + pins.filter { $0.key != key }.sorted { $0.key < $1.key }
            .map { $0.value.words(of: CircuitKey.configuration(of: $0.key)) }
    }
}

// MARK: - The bar at the foot of the list

/// How far timing a circuit's sessions again has come, and what it changed, until dismissed.
struct CircuitTimingBar: View {
    private var model = LogbookModel.shared

    var body: some View {
        if let activity = model.circuitRetimer.activity {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 10) {
                    if let trouble = activity.trouble {
                        self.trouble(trouble, canTryAgain: activity.canTryAgain)
                    } else if activity.isReading {
                        reading(activity)
                    } else {
                        summary(activity)
                    }
                }
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(.bar)
            // It comes and goes by itself, at the foot of a window that may not have the keyboard.
            .onChange(of: activity.isReading ? nil : activity.trouble ?? activity.summary, initial: true) { _, words in
                if let words { AccessibilityNotification.Announcement(words).post() }
            }
        }
    }

    @ViewBuilder private func reading(_ activity: CircuitTimingActivity) -> some View {
        ProgressView(value: Double(activity.done), total: Double(max(activity.total, 1)))
            .frame(width: 120)
            .accessibilityLabel("Reading the circuit's sessions again")
        Text(activity.line).font(.callout).lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("logbook.circuitTiming.line")
        Button("Stop") { model.circuitRetimer.stop() }
            .help("Leaves the sessions not read yet as they are; they can be read again later")
            .accessibilityIdentifier("logbook.circuitTiming.stop")
    }

    @ViewBuilder private func summary(_ activity: CircuitTimingActivity) -> some View {
        LogbookBarWords(words: activity.summary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("logbook.circuitTiming.summary")
        if !activity.circuitKey.isEmpty {
            Button("Show") {
                model.requestedView = .sessions(circuit: activity.circuitKey, title: activity.title)
            }
            .help("Show the sessions at \(activity.title)")
            .accessibilityIdentifier("logbook.circuitTiming.show")
        }
        if activity.canUndo {
            Button("Undo") { model.circuitRetimer.undoShown() }
                .accessibilityLabel("Undo the Change to \(activity.title.isEmpty ? "These Sessions" : activity.title)")
                .help("Puts back what these sessions had, and the circuit's line or sectors if they were changed")
                .accessibilityIdentifier("logbook.circuitTiming.undo")
        }
        dismiss
    }

    @ViewBuilder private func trouble(_ words: String, canTryAgain: Bool) -> some View {
        Label {
            LogbookBarWords(words: words)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityIdentifier("logbook.circuitTiming.trouble")
        if canTryAgain {
            Button("Try Again") { model.circuitRetimer.tryAgain() }
                .accessibilityIdentifier("logbook.circuitTiming.tryAgain")
        }
        dismiss
    }

    private var dismiss: some View {
        Button("Dismiss", systemImage: "xmark") { model.circuitRetimer.dismiss() }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .help("Dismiss")
            .accessibilityIdentifier("logbook.circuitTiming.dismiss")
    }
}

// MARK: - Sessions behind their circuit

/// Above the sessions, when some are timed by their circuit's line as it was, have no laps and were not tried by it, or
/// are split into other sectors than it has now: offered and never done unasked, as it reads their files and can change
/// a best lap.
struct CircuitTimingOffer: View {
    /// The sessions on show.
    let entries: [LogbookEntry]
    private var model = LogbookModel.shared
    @Environment(\.undoManager) private var undoManager

    init(entries: [LogbookEntry]) { self.entries = entries }

    var body: some View {
        let retimer = model.circuitRetimer
        let behind = retimer.behind(in: entries, definitions: model.trackDefinitions)
        if !behind.toTime.isEmpty {
            row(
                TimingsBehind.words(line: behind.line.count, untimed: behind.untimed.count),
                button: (behind.toTime.count == 1 ? "Time It" : "Time Them") + (behind.line.isEmpty ? "" : " Again"),
                id: "line", help: "Reads the files again and times their laps by the line there is now"
            ) { retimer.follow(.line, of: behind.toTime, title: "", undo: undoManager) }
        }
        if !behind.sectors.isEmpty {
            row(
                TimingsBehind.words(sectors: behind.sectors.count), button: "Read Sectors Again", id: "sectors",
                help: "Reads the files again for the times of the sectors; the laps stay as they are"
            ) { retimer.follow(.sectors, of: behind.sectors, title: "", undo: undoManager) }
        }
    }

    private func row(
        _ words: String, button: String, id: String, help: String, action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(words).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("logbook.behind.\(id).text")
                Spacer()
                Button(button, action: action).help(help).accessibilityIdentifier("logbook.behind.\(id).read")
            }
            .padding(.horizontal).padding(.vertical, 8)
            Divider()
        }
    }
}

// MARK: - On the circuit's card

/// What the card says of the circuit's start/finish and sectors, and the way to them.
struct CircuitTimingRow: View {
    let line: String
    /// Opens the sheet on one of the circuit's sessions; `nil` with none to show the line on.
    let open: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(line, systemImage: "flag.checkered")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line)
                .accessibilityIdentifier("circuit.card.timing")
            if let open {
                Button(StartFinishRequest.title, action: open)
                    .buttonStyle(.link)
                    .fixedSize()
                    .help("Place or move the circuit's start/finish line and its sectors on the map of a session here")
                    .accessibilityIdentifier("circuit.card.startFinish")
            }
        }
    }
}

extension LogbookWindow {
    /// `nil` at a place the app does not know, for which no line is kept.
    func circuitTimingRow(at key: String) -> CircuitTimingRow? {
        guard LogbookModel.canPlan(key) else { return nil }
        let session = CircuitTimingSession(in: model.entries, at: key)
        return CircuitTimingRow(
            line: CircuitTimingLine.make(key: key, definitions: model.trackDefinitions),
            open: session.map { session in
                { model.startFinish = StartFinishRequest(entry: session.entry, choosing: session.choosing) }
            })
    }
}
