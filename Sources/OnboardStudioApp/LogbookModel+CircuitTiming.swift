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
        case .overtaken: "The session was changed while its file was read, so its laps are as they were. Try again."
        case .notSaved: "The Logbook could not be written, so the session's laps are as they were."
        case .lineNotKept: "The circuit's line could not be saved, so everything is as it was."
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

    /// Shows the sessions as they were just written, and has what was made of them made again.
    private func retimed(_ ids: Set<UUID>) {
        for id in ids {
            // After Undo, what timed it may have to be found out again.
            timingSearch[id] = nil
            if let entry = AppLogbook.shared.entry(id: id) { replaceEntry(with: entry) }
        }
        dropReadings()
    }

    /// The circuit's line of `entry` moved to `line`, for `configuration`; `nil` at a place the app does not know.
    func circuitMove(
        of entry: LogbookEntry, to line: LapLineSpec, configuration: String?, turns: [TurnName]? = nil
    ) -> CircuitLineMove? {
        guard let circuit = entry.circuitID.flatMap(CircuitCatalog.circuit(id:)) else { return nil }
        return CircuitLineMove(
            key: CircuitKey.make(circuit.id, configuration: configuration),
            title: CircuitKey.title(entry.title, configuration: configuration), line: line, turns: turns,
            fresh: TrackDefinition(
                circuitID: circuit.id, configuration: configuration, name: circuit.name, latitude: circuit.latitude,
                longitude: circuit.longitude))
    }

    /// What `move` does beside timing the session it is made from: which others it reaches, and the turns it would
    /// have counted another way under a goal or the plan.
    func reach(of move: CircuitLineMove, from id: UUID, basis: SessionTimingBasis) async -> CircuitReach {
        let (retiming, missing) = await circuitRetimer.reach(moving: move.key, to: move.line, besides: id)
        let kept = TurnPins.Kept(
            definition: TrackLibrary.app.definition(id: move.key), key: move.key, goals: goals, plan: plans[move.key])
        var pins: TurnPins?
        if let kept {
            pins = await Task.detached(priority: .userInitiated) {
                TurnPins(kept, before: basis.session, after: basis.file.timed(by: move.line))
            }.value
        }
        return CircuitReach(line: move.line, words: retiming.words(missing: missing), pins: pins)
    }

    /// Moves the circuit's line, with the session it was moved from timed first; the others follow in the background.
    func move(
        _ move: CircuitLineMove, from id: UUID, by timing: SessionTiming, name: String, undo: UndoManager?
    ) async -> TimingProblem? {
        await circuitRetimer.move(move, timing: id, by: timing, name: name, undo: undo)
    }
}

/// What moving a circuit's line does to its other sessions and its turns, said before Done.
struct CircuitReach: Equatable {
    /// The line it was worked out for.
    var line: LapLineSpec
    var words: String
    var pins: TurnPins?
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
                    if activity.isReading { reading(activity) } else { summary(activity) }
                }
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(.bar)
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
        Text(activity.summary).font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("logbook.circuitTiming.summary")
        if !activity.circuitKey.isEmpty {
            Button("Show") {
                model.requestedView = .sessions(circuit: activity.circuitKey, title: activity.title)
            }
            .help("Show the sessions at \(activity.title)")
            .accessibilityIdentifier("logbook.circuitTiming.show")
        }
        Button("Undo") { model.circuitRetimer.undoShown() }
            .help("Puts back the laps these sessions had, and the circuit's line if it was moved")
            .accessibilityIdentifier("logbook.circuitTiming.undo")
        Button("Dismiss", systemImage: "xmark") { model.circuitRetimer.dismiss() }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .help("Dismiss")
            .accessibilityIdentifier("logbook.circuitTiming.dismiss")
    }
}

// MARK: - Sessions behind their circuit

/// Above the sessions, when some are timed by their circuit's line as it was, or split into other sectors than it has
/// now: offered and never done unasked, as it reads their files and can change a best lap.
struct CircuitTimingOffer: View {
    /// The sessions on show.
    let entries: [LogbookEntry]
    private var model = LogbookModel.shared
    @Environment(\.undoManager) private var undoManager

    init(entries: [LogbookEntry]) { self.entries = entries }

    var body: some View {
        // Not those being read, nor those this run could not read.
        let retimer = model.circuitRetimer
        let asked = entries.filter { !retimer.pending.contains($0.id) && retimer.left[$0.id] == nil }
        let behind = TimingsBehind(in: asked, definitions: model.trackDefinitions)
        if !behind.line.isEmpty {
            row(
                TimingsBehind.words(line: behind.line.count),
                button: behind.line.count == 1 ? "Time It Again" : "Time Them Again", id: "line",
                help: "Reads the files again and times their laps by the line there is now"
            ) { retimer.follow(.line, of: behind.line, title: "", undo: undoManager) }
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
                    .help("Place or move the circuit's start/finish line on the map of a session here")
                    .accessibilityIdentifier("circuit.card.startFinish")
            }
        }
    }
}

extension LogbookWindow {
    /// `nil` at a place the app does not know, for which no line is kept.
    func circuitTimingRow(at key: String) -> CircuitTimingRow? {
        guard LogbookModel.canPlan(key) else { return nil }
        let here = model.entries.filter {
            LogbookFilter.circuitKey(of: $0) == key && !$0.isRuns && $0.lapMeasurement != nil
        }
        // One its line times shows what moving it does, and one nothing times what placing one does; else the best
        // session there, which has laps of its file's own.
        let shown = [here.filter { $0.lapTiming?.source == .circuit }, here.filter(\.isUntimed), here]
            .first { !$0.isEmpty }
        let entry = shown?.min { ($0.bestLap ?? .infinity) < ($1.bestLap ?? .infinity) }
        return CircuitTimingRow(
            line: CircuitTimingLine.make(key: key, definitions: model.trackDefinitions),
            open: entry.map { entry in { model.startFinish = StartFinishRequest(entry: entry, choosing: .circuit) } })
    }
}
