import Foundation
import ProjectModel
import TelemetryKit

/// What is to be done to a circuit from its card, or from a video (#934): asked about where it changes sessions, or
/// another circuit.
public struct CircuitQuestion: Identifiable, Sendable {
    public let id = UUID()
    public var title: String
    public var words = ""
    /// The button that does it.
    public var answer: String
    public var change: CircuitChange
    /// The step in Edit ▸ Undo.
    public var name: String
    /// Said once it is done.
    public var done: String
    /// The same in the Logbook's bar, where a video did it.
    public var doneFromVideo: String
    public var kind = CircuitQuestionKind.change
    /// The line the sessions go by afterwards: the circuit's, or where that goes, the usual layout's.
    public var line: LapLineSpec?

    /// The question with what `more` says after what it says already.
    public mutating func say(_ more: [String]) {
        words = ([words] + more).filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension TrackDefinition {
    /// One with nothing in it, to begin for `circuit`.
    public init(beginning circuit: Circuit, configuration: String?) {
        self.init(
            circuitID: circuit.id, configuration: configuration, name: circuit.name, latitude: circuit.latitude,
            longitude: circuit.longitude)
    }
}

// MARK: - Going back to the app's line, or to none

extension CircuitQuestion {
    /// For the definition `kept` under `key` where the app came with `shipped`; `nil` where there is nothing to go back
    /// from. `usual` gives the line of the circuit's usual layout.
    public static func resetting(
        _ key: String, title: String, kept: TrackDefinition?, shipped: TrackDefinition?,
        usual: () -> LapLineSpec?
    ) -> CircuitQuestion? {
        let reset = CircuitDefinitionReset(shipped: shipped)
        let change: CircuitChange? =
            switch reset {
            case .builtIn: shipped.flatMap { .usingBuiltIn($0, over: kept, title: title) }
            case .remove: kept.flatMap { .removing(from: $0, title: title) }
            }
        guard let change else { return nil }
        // Where a configuration's own line goes, the usual layout's times its sessions.
        let usual = change.removesLine && CircuitKey.base(of: key) != key ? usual() : nil
        return CircuitQuestion(
            title: reset.question(at: title),
            words: reset.words(
                sectors: change.sectors ?? kept?.sectors ?? SectorSpec(), goesByUsualLayout: usual != nil),
            answer: reset.answer, change: change, name: reset.title,
            done: reset == .builtIn
                ? "\(title) has its built-in line and sectors." : "\(title) has no line and sectors of its own.",
            doneFromVideo: reset == .builtIn
                ? "\(title) was given its built-in line and sectors from a video."
                : "The line and sectors of \(title) were removed from a video.",
            kind: reset.kind, line: change.line ?? usual)
    }
}

// MARK: - A file someone handed the driver

/// What importing a definition file comes to, before anything is changed.
public enum CircuitImport: Sendable {
    /// Why it is not taken.
    case refused(String)
    /// For a place the app does not know, for which no line is kept.
    case unknownPlace(name: String)
    /// The circuit has all that is in it, and that is said.
    case nothingNew(String)
    /// `isElsewhere` where it is for another circuit than the one it was asked for on.
    case question(CircuitQuestion, isElsewhere: Bool)

    /// `key` is the circuit's it is imported on, `nil` for a file at none; `kept` gives what is kept under a key.
    public init(_ received: ReceivedDefinition, named file: String, at key: String?, kept: (String) -> TrackDefinition?)
    {
        if let much = received.asksTooMuch {
            self = .refused("\(file) \(much), so nothing was imported.")
            return
        }
        let given = received.definition
        let place = CircuitDefinitionFile(given, askedAt: key ?? "") { CircuitCatalog.circuit(id: $0)?.name }
        guard let circuit = given.circuitID.flatMap(CircuitCatalog.circuit(id:)) else {
            self = .unknownPlace(name: given.title)
            return
        }
        let title = CircuitKey.title(circuit.name, configuration: given.configuration)
        guard
            let change = CircuitChange.importing(
                given, saysSectors: received.saysSectors, over: kept(given.id), title: title,
                fresh: TrackDefinition(beginning: circuit, configuration: given.configuration))
        else {
            self = .nothingNew(
                ["\(title) has all that is in the file already.", received.leftOut].compactMap(\.self)
                    .joined(separator: " "))
            return
        }
        var question = CircuitQuestion(
            title: "Import the track definition of \(title)?", answer: "Import", change: change,
            name: "Import Track Definition",
            done: ["Imported the track definition of \(title).", received.leftOut].compactMap(\.self)
                .joined(separator: " "),
            doneFromVideo: "Imported the track definition of \(title) from a video.", line: change.line)
        guard place != .here else {
            self = .question(question, isElsewhere: false)
            return
        }
        (question.kind, question.title) = (.elsewhere, "This file is for \(title).")
        self = .question(question, isElsewhere: true)
    }
}

// MARK: - What a video has

extension CircuitChange {
    /// What a video's file was given, in place of what is `kept` for its circuit; `nil` where that says nothing else.
    ///
    /// What the video has none of stays: turns with no names, and three equal parts, which a project cannot say were
    /// chosen. Runs go between a start and a finish that are the course's, and are not divided: only the turns are the
    /// circuit's there.
    public static func saving(
        _ settings: DataInputSettings, over kept: TrackDefinition?, title: String, fresh: TrackDefinition
    ) -> CircuitChange? {
        var change = CircuitChange(key: fresh.id, title: title, fresh: fresh)
        change.isLineWhole = true
        if !settings.timesRuns {
            if let line = settings.lapLine, line != kept?.startFinish { change.line = line }
            let sectors = settings.sectors.cut
            if sectors != SectorSpec(), sectors != kept?.sectors.cut { change.sectors = sectors }
        }
        var turns = fresh
        (turns.turnNames, turns.cornerLabels) = (settings.turnNames, settings.cornerLabels)
        turns.turnsSetByHand = settings.turnsSetByHand
        if turns.hasTurns, kept?.hasSameTurns(as: turns) != true { change.imported = turns }
        return change.parts.isEmpty ? nil : change
    }

    /// "start/finish, sectors and turn names", those of them it changes.
    var savedWords: String {
        let names = [(parts.contains(.line), "start/finish"), (parts.contains(.sectors), "sectors")]
        return (names.filter(\.0).map(\.1) + (changesTurns ? ["turn names"] : [])).formatted(
            .list(type: .and).locale(Locale(identifier: "en_GB")))
    }
}

/// What **Save Start/Finish, Sectors and Corner Names for This Track** comes to, before anything is changed.
public enum CircuitSaving: Sendable {
    case question(CircuitQuestion)
    /// Why there is nothing to save.
    case nothing(String)

    public init(_ settings: DataInputSettings, over kept: TrackDefinition?, title: String, fresh: TrackDefinition) {
        guard let change = CircuitChange.saving(settings, over: kept, title: title, fresh: fresh) else {
            let hasSome =
                !settings.turnNames.isEmpty || !settings.cornerLabels.isEmpty
                || (!settings.timesRuns && (settings.lapLine != nil || settings.sectors.cut != SectorSpec()))
            self = .nothing(
                hasSome
                    ? "\(title) has these already."
                    : settings.timesRuns
                        ? "A start and a finish are kept with the session, and no turns are named here, so there is "
                            + "nothing to save for \(title)."
                        : "No start/finish, sectors or turn names are set here, so there is nothing to save for "
                            + "\(title)."
            )
            return
        }
        let onlyTurns = change.parts == .turns
        self = .question(
            CircuitQuestion(
                title: "Save these for \(title)?", answer: "Save", change: change,
                name: "Save Start/Finish, Sectors and Turns",
                done: "Saved the \(change.savedWords) for \(title)."
                    + (onlyTurns ? " Videos that follow this circuit have the new names." : ""),
                doneFromVideo: "Saved the \(change.savedWords) for \(title) from a video.", line: change.line))
    }
}
