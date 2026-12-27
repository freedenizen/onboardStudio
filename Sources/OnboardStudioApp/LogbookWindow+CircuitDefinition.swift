import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - A circuit's definition: imported, exported, or as it came with the app (#934)

/// What is to be done to a circuit from its card, asked about where it changes sessions, or another circuit.
struct CircuitQuestion: Identifiable {
    let id = UUID()
    var title: String
    var words: String
    /// The button that does it.
    var answer: String
    var change: CircuitChange
    /// The step in Edit ▸ Undo.
    var name: String
    /// Said in the Logbook once it is done.
    var done: String
    var kind = CircuitQuestionKind.change
}

/// The question being got ready, and the definitions that came with the app, by their circuit.
struct CircuitDefinitionAsking {
    var asking: Task<Void, Never>?
    var shipped: [String: TrackDefinition?] = [:]
}

/// What the card's menu and the File menu offer for the circuit chosen.
struct CircuitDefinitionActions {
    /// The circuit, with its configuration.
    var title: String
    var reset: CircuitDefinitionReset
    var importFile: () -> Void
    /// `nil` with nothing to export.
    var export: (() -> Void)?
    /// `nil` where the line and the sectors are the app's already, or there are none to remove.
    var resetTiming: (() -> Void)?
}

/// The same three, on the card and in File. There they say which circuit they are for.
struct CircuitDefinitionItems: View {
    let actions: CircuitDefinitionActions?
    var saysWhere = false

    var body: some View {
        let place = saysWhere ? actions?.title : nil
        Button(place.map { "Import Track Definition for \($0)…" } ?? "Import Track Definition…") {
            actions?.importFile()
        }
        .disabled(actions == nil)
        Button(place.map { "Export Track Definition of \($0)…" } ?? "Export Track Definition…") {
            actions?.export?()
        }
        .disabled(actions?.export == nil)
        let reset = actions?.reset ?? .builtIn
        Button(place.map { "\(reset.title) at \($0)" } ?? reset.title) { actions?.resetTiming?() }
            .disabled(actions?.resetTiming == nil)
    }
}

/// The card's More menu.
struct CircuitDefinitionMenu: View {
    let actions: CircuitDefinitionActions

    var body: some View {
        Menu {
            CircuitDefinitionItems(actions: actions)
        } label: {
            Label("More for This Circuit", systemImage: "ellipsis.circle")
        }
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Import or export this circuit's track definition, or go back to the one the app came with")
        .accessibilityIdentifier("circuit.card.more")
    }
}

/// Asks before a circuit is changed where that reaches sessions, or is not for the circuit chosen.
struct CircuitQuestionAlert: ViewModifier {
    @Binding var question: CircuitQuestion?
    let answer: (CircuitQuestion) -> Void

    func body(content: Content) -> some View {
        content.alert(
            question?.title ?? "", isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
            presenting: question
        ) { question in
            if question.kind.returnCancels {
                Button(question.answer, role: question.kind.isDestructive ? .destructive : nil) { answer(question) }
                Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
            } else {
                Button(question.answer) { answer(question) }.keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text($0.words)
        }
    }
}

/// The sheets about a circuit, and the question. Kept out of the window's body for its length.
struct CircuitSheets: ViewModifier {
    let window: LogbookWindow
    @Bindable var model: LogbookModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.turnNaming) { window.turnNamingSheet($0) }
            .sheet(item: $model.trackEdges, onDismiss: model.measureNewEdges) { window.trackEdgesSheet($0) }
            .sheet(item: $model.startFinish) { window.startFinishSheet($0) }
            .onChange(of: RequestedTiming.shared.session, initial: true) { window.showRequestedTiming() }
            .onChange(of: window.hasASheetUp) { window.showRequestedTiming() }
            .modifier(
                CircuitQuestionAlert(question: $model.circuitQuestion) { question in
                    Task { await window.make(question) }
                })
    }
}

extension LogbookWindow {
    var circuitSheets: CircuitSheets { CircuitSheets(window: self, model: model) }

    /// For the circuit whose card is showing; `nil` with none, or at a place the app does not know.
    var definitionActionsOnShow: CircuitDefinitionActions? {
        guard view == .sessions, let circuit = cardCircuit else { return nil }
        return definitionActions(at: circuit.key)
    }

    func definitionActions(at key: String) -> CircuitDefinitionActions? {
        guard let circuit = CircuitCatalog.circuit(id: CircuitKey.base(of: key)) else { return nil }
        let title = CircuitKey.title(circuit.name, configuration: CircuitKey.configuration(of: key))
        let kept = model.trackDefinitions.first { $0.id == key }
        let shipped = model.shippedDefinition(key)
        let reset = CircuitDefinitionReset(shipped: shipped)
        let change = Self.resetting(reset, shipped: shipped, kept: kept, title: title)
        return CircuitDefinitionActions(
            title: title, reset: reset, importFile: { importDefinition(at: key) },
            export: kept?.isWorthSharing == true ? { exportDefinition(at: key) } : nil,
            resetTiming: change.map { change in { ask(reset, change, title: title) } })
    }

    private static func resetting(
        _ reset: CircuitDefinitionReset, shipped: TrackDefinition?, kept: TrackDefinition?, title: String
    ) -> CircuitChange? {
        switch reset {
        case .builtIn: shipped.flatMap { .usingBuiltIn($0, over: kept, title: title) }
        case .remove: kept.flatMap { .removing(from: $0, title: title) }
        }
    }

    private func ask(_ reset: CircuitDefinitionReset, _ change: CircuitChange, title: String) {
        let kept = model.trackDefinitions.first { $0.id == change.key }
        // Where a configuration's own line goes, the usual layout's times its sessions.
        let usual =
            change.removesLine && CircuitKey.base(of: change.key) != change.key
            ? model.trackDefinitions.first { $0.id == CircuitKey.base(of: change.key) }?.startFinish : nil
        let words = reset.words(
            sectors: change.sectors ?? kept?.sectors ?? SectorSpec(), goesByUsualLayout: usual != nil)
        begin(
            CircuitQuestion(
                title: reset.question(at: title), words: words, answer: reset.answer, change: change,
                name: reset.title,
                done: reset == .builtIn
                    ? "\(title) has its built-in line and sectors." : "\(title) has no line and sectors of its own.",
                kind: reset.kind),
            line: change.line ?? usual)
    }

    func exportDefinition(at key: String) {
        let library = TrackLibrary.app
        guard let kept = library.definition(id: key),
            let url = OpenPanels.chooseTrackDestination(suggestedName: kept.title)
        else { return }
        do {
            try TrackLibrary.write(library.forSharing(kept), to: url)
            message = "Exported \(kept.title).\(kept.edges?.leftOutOfExport ?? "")"
        } catch {
            message = "Could not export the track: \(error.localizedDescription)"
        }
    }

    func importDefinition(at key: String) {
        guard let url = OpenPanels.chooseTrack() else { return }
        let received: ReceivedDefinition
        do {
            // As the library files it, whatever its case and punctuation: the name the sessions carry.
            received = try ReceivedDefinition(from: url).filed(
                as: [key] + model.entries.map(LogbookFilter.circuitKey) + model.trackDefinitions.map(\.id))
        } catch {
            message = "\(url.lastPathComponent) is not a track definition that can be read."
            return
        }
        let file = received.definition
        if let much = received.asksTooMuch {
            message = "\(url.lastPathComponent) \(much), so nothing was imported."
            return
        }
        let place = CircuitDefinitionFile(file, askedAt: key) { CircuitCatalog.circuit(id: $0)?.name }
        if case .unknown(let name) = place {
            message = "The file is for \(name), a place the app does not know, so there is no circuit to keep it for."
            return
        }
        guard let circuit = file.circuitID.flatMap(CircuitCatalog.circuit(id:)) else { return }
        let title = CircuitKey.title(circuit.name, configuration: file.configuration)
        let fresh = TrackDefinition(
            circuitID: circuit.id, configuration: file.configuration, name: circuit.name, latitude: circuit.latitude,
            longitude: circuit.longitude)
        guard
            let change = CircuitChange.importing(
                file, saysSectors: received.saysSectors, over: TrackLibrary.app.definition(id: file.id),
                title: title, fresh: fresh)
        else {
            message = ["\(title) has all that is in the file already.", received.leftOut].compactMap(\.self)
                .joined(separator: " ")
            return
        }
        var question = CircuitQuestion(
            title: "Import the track definition of \(title)?", words: "", answer: "Import", change: change,
            name: "Import Track Definition",
            done: ["Imported the track definition of \(title).", received.leftOut].compactMap(\.self)
                .joined(separator: " "))
        if case .elsewhere = place {
            let here = CircuitKey.title(
                CircuitCatalog.circuit(id: CircuitKey.base(of: key))?.name ?? "",
                configuration: CircuitKey.configuration(of: key))
            question.kind = .elsewhere
            question.title = "This file is for \(title)."
            question.words =
                "You chose \(here), which stays as it is. Import keeps what is in the file for \(title); Cancel "
                + "changes nothing."
        }
        if let leftOut = received.leftOut {
            question.words = [question.words, leftOut].filter { !$0.isEmpty }.joined(separator: " ")
        }
        begin(question, line: change.line)
    }

    /// Finds what `question` does to the sessions there, and asks; or does it at once where it reaches none.
    private func begin(_ question: CircuitQuestion, line: LapLineSpec?) {
        // Where files have to be read to say it, that is seen.
        let looking = "Looking at the sessions at \(question.change.title)…"
        let notice = Task {
            try await Task.sleep(for: .milliseconds(500))
            message = looking
        }
        model.circuitDefinitions.asking?.cancel()
        model.circuitDefinitions.asking = Task {
            var question = question
            let reach = await model.reach(of: question.change, to: line)
            notice.cancel()
            if message == looking { message = nil }
            guard !Task.isCancelled else { return }
            question.change.pinned = reach.pinned
            guard question.kind.isAlwaysAsked || reach.isAny else { return await make(question) }
            question.words = ([question.words, reach.words] + reach.pinWords).filter { !$0.isEmpty }
                .joined(separator: " ")
            model.circuitQuestion = question
        }
    }

    func make(_ question: CircuitQuestion) async {
        let problem = await model.circuitRetimer.make(question.change, name: question.name, undo: undoManager)
        message = problem?.words ?? question.done
    }
}

extension TrackEdges {
    /// What an export says of edges measured on a company's satellite picture, which are the driver's alone (#942).
    var leftOutOfExport: String? {
        guard !mayBeHandedOn, let company = measuringCompany else { return nil }
        return " Its track edges were measured on a picture from \(company), for your own use, and are left out."
    }
}

extension LogbookModel {
    /// What came with the app for the circuit under `key`, read once: the card asks whenever it is drawn.
    func shippedDefinition(_ key: String) -> TrackDefinition? {
        if let known = circuitDefinitions.shipped[key] { return known }
        let definition = TrackLibrary.app.builtInDefinition(id: key)
        circuitDefinitions.shipped[key] = .some(definition)
        return definition
    }

    /// What changing a circuit from its card does, said before it is done.
    struct CardReach {
        var words: String
        /// Whether any session is timed or split again.
        var isAny: Bool
        var pinned: [CircuitChange.Pinned]
        var pinWords: [String]
    }

    /// `line` is the one the sessions go by after `change`: its own, or the usual layout's in place of one taken away.
    func reach(of change: CircuitChange, to line: LapLineSpec?) async -> CardReach {
        let (retiming, missing) = await circuitRetimer.reach(of: change, besides: nil)
        var pins: [String: TurnPins] = [:]
        if change.changesLine, let line {
            pins = await circuitRetimer.pins(moving: change.key, to: line, goals: goals, includingItsOwn: true) {
                plans[$0]
            }
            // The file says what its turns are called.
            if change.changesTurns { pins[change.key] = nil }
        }
        let circuit = CircuitCatalog.circuit(id: CircuitKey.base(of: change.key))
        let sorted = pins.sorted { $0.key < $1.key }
        return CardReach(
            words: retiming.words(missing: missing), isAny: !retiming.due.isEmpty,
            pinned: sorted.map { key, pins in
                .init(
                    key: key, turns: pins.names,
                    fresh: circuit.map {
                        TrackDefinition(
                            circuitID: $0.id, configuration: CircuitKey.configuration(of: key), name: $0.name,
                            latitude: $0.latitude, longitude: $0.longitude)
                    })
            },
            pinWords: sorted.map { key, pins in
                key == change.key ? pins.words : pins.words(of: CircuitKey.configuration(of: key))
            })
    }
}
