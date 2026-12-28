import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - A circuit's definition: imported, exported, or as it came with the app (#934)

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
        let question = CircuitQuestion.resetting(key, title: title, kept: kept, shipped: shipped) {
            model.trackDefinitions.first { $0.id == CircuitKey.base(of: key) }?.startFinish
        }
        return CircuitDefinitionActions(
            title: title, reset: CircuitDefinitionReset(shipped: shipped), importFile: { importDefinition(at: key) },
            export: kept?.isWorthSharing == true ? { exportDefinition(at: key) } : nil,
            resetTiming: question.map { question in { begin(question) } })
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
        switch CircuitImport(
            received, named: url.lastPathComponent, at: key, kept: TrackLibrary.app.definition(id:))
        {
        case .refused(let words), .nothingNew(let words): message = words
        case .unknownPlace(let name):
            message = "The file is for \(name), a place the app does not know, so there is no circuit to keep it for."
        case .question(var question, let isElsewhere):
            if isElsewhere {
                let here = CircuitKey.title(
                    CircuitCatalog.circuit(id: CircuitKey.base(of: key))?.name ?? "",
                    configuration: CircuitKey.configuration(of: key))
                question.words =
                    "You chose \(here), which stays as it is. Import keeps what is in the file for "
                    + "\(question.change.title); Cancel changes nothing."
            }
            question.say([received.leftOut ?? ""])
            begin(question)
        }
    }

    /// Finds what `question` does to the sessions there, and asks; or does it at once where it reaches none.
    private func begin(_ question: CircuitQuestion) {
        // Where files have to be read to say it, that is seen.
        let looking = CircuitChangeWording.looking(at: question.change.title)
        let notice = Task {
            try await Task.sleep(for: .milliseconds(500))
            message = looking
        }
        model.circuitDefinitions.asking?.cancel()
        model.circuitDefinitions.asking = Task {
            let (question, isAsked) = await model.reachSaid(in: question)
            notice.cancel()
            if message == looking { message = nil }
            guard !Task.isCancelled else { return }
            guard isAsked else { return await make(question) }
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

    /// `question` with what it does to the sessions there, and whether it is to be asked. In a video, that others
    /// change as well is said: nothing there shows them.
    func reachSaid(in question: CircuitQuestion, inAVideo: Bool = false) async -> (
        question: CircuitQuestion, isAsked: Bool
    ) {
        var question = question
        let reach = await reach(of: question.change, to: question.line)
        question.change.pinned = reach.pinned
        guard question.kind.isAlwaysAsked || reach.isAny else { return (question, false) }
        let videos = inAVideo && reach.isAny ? CircuitChangeWording.videosFollow : ""
        question.say([reach.words, videos] + reach.pinWords)
        return (question, true)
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
                        TrackDefinition(beginning: $0, configuration: CircuitKey.configuration(of: key))
                    })
            },
            pinWords: sorted.map { key, pins in
                key == change.key ? pins.words : pins.words(of: CircuitKey.configuration(of: key))
            })
    }
}
