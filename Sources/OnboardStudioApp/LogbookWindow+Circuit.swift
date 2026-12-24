import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - Plans, kept for the circuit (#330, #460)

extension LogbookModel {
    func reloadPlans() {
        trackDefinitions = TrackLibrary.app.all()
        plans = Dictionary(
            trackDefinitions.compactMap { definition in definition.plan.map { (definition.id, $0) } },
            uniquingKeysWith: { first, _ in first })
    }

    /// A plan is kept on the circuit's track definition, so only for a circuit the catalogue knows.
    static func canPlan(_ circuitKey: String) -> Bool {
        CircuitCatalog.circuit(id: CircuitKey.base(of: circuitKey)) != nil
    }

    /// Writes the circuit's plan — none takes it away — as one step of the Logbook window's Undo,
    /// from the card or the Coaching window (#543).
    func savePlan(_ plan: NextSessionPlan?, for circuitKey: String, name: String, undo: UndoManager?) throws {
        guard let circuit = CircuitCatalog.circuit(id: CircuitKey.base(of: circuitKey)) else { return }
        let configuration = CircuitKey.configuration(of: circuitKey)
        let before = plans[circuitKey]
        let kept = plan.flatMap { $0.experiments.isEmpty ? nil : $0 }
        guard kept != before else { return }
        defer { reloadPlans() }
        if let kept {
            // A circuit planned for the first time keeps the plan alone: the logbook knows no
            // start/finish or sectors to give it, and a definition without them does not change
            // how the next file there is set up (`TrackDefinition.hasGeometry`).
            try TrackLibrary.app.remember(kept, id: circuitKey) {
                TrackDefinition(
                    circuitID: circuit.id, configuration: configuration, name: circuit.name,
                    latitude: circuit.latitude, longitude: circuit.longitude)
            }
        } else {
            try TrackLibrary.app.forgetPlan(id: circuitKey)
        }
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { try? model.savePlan(before, for: circuitKey, name: name, undo: undo) }
        }
        undo?.setActionName(name)
    }
}

// MARK: - The circuit's card (#460)

extension LogbookWindow {
    /// The circuit the sidebar has chosen, when it is one: "No circuit" is not a place to go back to.
    var selectedCircuit: (key: String, title: String)? {
        guard case .circuit(let key, let title) = scope, !key.isEmpty else { return nil }
        return (key, title)
    }

    /// A circuit whose card is showing, and whether the card offers a new day there.
    struct CardCircuit {
        let key: String
        let title: String
        let showsNewDay: Bool
    }

    /// The circuit whose card is showing: the one the sidebar has chosen, else an empty day's.
    var cardCircuit: CardCircuit? {
        if let circuit = selectedCircuit {
            return CardCircuit(key: circuit.key, title: circuit.title, showsNewDay: true)
        }
        guard let day = selectedDay, !day.circuitKey.isEmpty,
            !model.entries.contains(where: { $0.trackDayID == day.id }),
            model.plans[day.circuitKey] != nil
                || !CircuitBrief.make(entries: model.entries, circuitKey: day.circuitKey).isEmpty
        else { return nil }
        return CardCircuit(key: day.circuitKey, title: day.title, showsNewDay: false)
    }

    /// Above a circuit's sessions; above an empty day at a circuit, until its first session arrives.
    @ViewBuilder var circuitCard: some View {
        if let circuit = cardCircuit {
            card(for: circuit.key, title: circuit.title, showsNewDay: circuit.showsNewDay)
            Divider()
        }
    }

    private func card(for key: String, title: String, showsNewDay: Bool) -> some View {
        let brief = CircuitBrief.make(entries: model.entries, circuitKey: key)
        return CircuitCard(
            title: title, brief: brief, plan: model.plans[key], canPlan: LogbookModel.canPlan(key),
            showsNewDay: showsNewDay,
            newDay: {
                // A day is at a place, not on a layout: a course's next day is at its venue (#552),
                // a configuration's at its circuit (#549); which layout each session drove is its own.
                let course = model.entries.first { $0.course != nil && LogbookFilter.circuitKey(of: $0) == key }
                model.newDayCircuit = course.map(LogbookFilter.venueKey(of:)) ?? CircuitKey.base(of: key)
                model.newDayRequested = true
            },
            makePlan: lastVisitSession(at: key).map { entry in { coach(entry) } },
            nameTurns: nameTurns(at: key, title: title), trackEdges: trackEdges(at: key, title: title),
            turns: turnsLine(at: key), aerial: aerialRow(at: key),
            edges: CircuitEdgesLine.make(model.trackDefinitions.first { $0.id == key }?.edges),
            savePlan: { try? model.savePlan($0, for: key, name: $1, undo: undoManager) },
            goals: model.goals(at: key).map { GoalProgress.make($0, entries: model.entries) },
            speed: units.speed, corners: cornerLabels(at: key), cars: carsDriven(at: key),
            addGoal: { model.addGoal($0, undo: undoManager) }, removeGoal: { model.removeGoal($0, undo: undoManager) }
        )
        .id(key)
        // What a popover opened from the card gives the keyboard back to (#711).
        .environment(\.giveSessionsTheKeyboard) { sessionsFocused = true }
    }

    /// The card's line about the circuit's aerial photo (#918): its configurations share one. `nil` at a
    /// place the catalogue does not know, and with nothing to say or to get.
    private func aerialRow(at key: String) -> CircuitAerialRow? {
        guard let circuit = AerialPhotoPlan.circuit(forKey: key) else { return nil }
        let photos = AerialPhotos.shared
        let record = photos.records[circuit.id]
        let keys = AerialPhotoKeys.shared.known
        let line = [
            AerialPhotoPlan.line(for: circuit, record: record, keys: keys),
            AerialPhotoPlan.measuringLine(for: circuit, record: record, keys: keys),
        ].compactMap(\.self)
        let sources = AerialPhotoPlan.askable(at: circuit, keys: keys, byHand: true)
        // Laps being held against a photo that is there already are nothing to wait for.
        let isGetting = record?.hasPhoto != true && photos.underWay.contains(circuit.id)
        let canGet =
            record?.hasPhoto != true && !sources.isEmpty
            && AerialPhotoPlan.due(at: circuit, in: model.entries) != nil
        guard !line.isEmpty || isGetting || canGet else { return nil }
        return CircuitAerialRow(
            line: line.isEmpty ? nil : line.joined(separator: ". "),
            asked: AerialPhotoSource.asked(sources, joined: .or), isGetting: isGetting,
            get: canGet ? { await model.getAerialPhoto(of: circuit) } : nil,
            key: AerialPhotoPlan.keyWanted(at: circuit, record: record, keys: keys)
                ?? AerialPhotoPlan.measuringKeyWanted(at: circuit, record: record, keys: keys))
    }

    /// The quickest session of the latest day at the circuit: what Make a Plan in Coaching… reads.
    func lastVisitSession(at key: String) -> LogbookEntry? {
        let here = model.entries.filter { LogbookFilter.circuitKey(of: $0) == key && $0.bestLap != nil }
        let calendar = Calendar.current
        guard let latest = here.compactMap({ $0.date.map(calendar.startOfDay) }).max() else { return nil }
        return here.filter { $0.date.map(calendar.startOfDay) == latest }.min { ($0.bestLap ?? 0) < ($1.bestLap ?? 0) }
    }
}

// MARK: - Naming the turns (#550)

extension LogbookWindow {
    /// The session whose best lap the turns at `key` are named on: the personal best there, the
    /// cleanest lap the logbook has of the circuit. `nil` for a circuit named by hand, as a plan is.
    func namingSource(at key: String) -> LogbookEntry? {
        guard LogbookModel.canPlan(key), let best = PersonalBests.best(in: model.entries, circuitKey: key) else {
            return nil
        }
        return model.entries.first { $0.id == best.entryID }
    }

    /// Opens Name Turns… for the circuit and configuration keyed `key`; `nil` with no lap there to
    /// name them on. What the card's button and Session ▸ Name Turns… both call (#819).
    func nameTurns(at key: String, title: String) -> (() -> Void)? {
        namingSource(at: key).map { entry in
            { model.turnNaming = TurnNamingRequest(key: key, title: title, entry: entry) }
        }
    }

    /// Session ▸ Name Turns… (#819): the circuit whose card is showing, else the circuit of the
    /// session whose detail is on show — what someone looking at either means by "this circuit".
    var nameTurnsOnShow: (() -> Void)? {
        if view == .sessions, let circuit = cardCircuit { return nameTurns(at: circuit.key, title: circuit.title) }
        guard let entry = shownEntry else { return nil }
        return nameTurns(at: LogbookFilter.circuitKey(of: entry), title: entry.circuitTitle)
    }

    /// The card's line about the circuit's turns (#819), read from its definition as the Logbook
    /// keeps it — so it changes the moment Name Turns… is done, and back with Edit ▸ Undo — and the
    /// corners the best session there found on its best lap.
    func turnsLine(at key: String) -> String? {
        let definition = model.trackDefinitions.first { $0.id == key }
        let best = namingSource(at: key)
        let turns = best.flatMap { $0.needsCornerReading ? nil : $0.corners.count }
        return CircuitTurnsLine.make(definition: definition, turns: turns)
    }

    func turnNamingSheet(_ request: TurnNamingRequest) -> some View {
        let definition = TrackLibrary.app.definition(id: request.key)
        return TurnNamingSheet(
            request: request, load: { await model.session(for: request.entry) },
            pinned: definition?.turnNames ?? [], legacy: definition?.cornerLabels ?? [],
            setByHand: definition?.turnsSetByHand ?? false,
            save: { model.saveTurnNames($0, setByHand: $1, for: request.key, undo: undoManager) })
    }
}

extension LogbookModel {
    /// Keeps `names` as the turn names of the circuit and configuration keyed `key` — and as its
    /// turns, when `setByHand` (#794) — as one step of the Logbook window's Undo, and reads the
    /// corners of the sessions there again by them (#550).
    func saveTurnNames(_ names: [TurnName], setByHand: Bool = false, for key: String, undo: UndoManager?) {
        guard let circuit = CircuitCatalog.circuit(id: CircuitKey.base(of: key)) else { return }
        let library = TrackLibrary.app
        let before = library.definition(id: key)
        var definition =
            before
            ?? TrackDefinition(
                circuitID: circuit.id, configuration: CircuitKey.configuration(of: key), name: circuit.name,
                latitude: circuit.latitude, longitude: circuit.longitude)
        guard definition.turnNames != names || definition.turnsSetByHand != setByHand else { return }
        definition.turnNames = names
        definition.turnsSetByHand = setByHand
        // The pinned names are read from now on; the list from before would only mislead (#548).
        if !names.isEmpty { definition.cornerLabels = [] }
        try? library.save(definition)
        afterTurnNamesChanged(at: key)
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.restoreTurnNames(before, for: key, names: names, setByHand: setByHand, undo: undo)
            }
        }
        undo?.setActionName("Name Turns")
    }

    /// Undo of `saveTurnNames`: the turns as they were, and Redo back to `names`.
    private func restoreTurnNames(
        _ before: TrackDefinition?, for key: String, names: [TurnName], setByHand: Bool, undo: UndoManager?
    ) {
        // Only the turns: edges measured or a plan made since are no part of the naming (#918).
        try? TrackLibrary.app.restoreTurns(of: before, id: key)
        afterTurnNamesChanged(at: key)
        undo?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.saveTurnNames(names, setByHand: setByHand, for: key, undo: undo) }
        }
        undo?.setActionName("Name Turns")
    }

    /// The sessions at `key` read their corners again with the circuit's names, off the main
    /// thread, so Trends, goals and the card call the turns what the driver just called them.
    private func afterTurnNamesChanged(at key: String) {
        reloadPlans()
        let ids = entries.filter { LogbookFilter.circuitKey(of: $0) == key }.map(\.id)
        for id in ids { sessions[id] = nil }
        let logbook = AppLogbook.shared
        let (tracks, mappings) = (TrackLibrary.app, mappings)
        Task {
            await Task.detached(priority: .utility) {
                for id in ids {
                    guard var entry = logbook.entry(id: id),
                        let session = LogbookReferences.load(entry, through: mappings, tracks: tracks)
                    else { continue }
                    entry.readCorners(of: session)
                    try? logbook.save(entry)
                }
            }.value
            reload()
        }
    }
}
