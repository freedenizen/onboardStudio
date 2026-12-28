import Foundation
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// A change to the circuit of a data file, asked about over its video (#934).
struct VideoCircuitAsk {
    let action: VideoCircuitRights.Action
    var question: CircuitQuestion
    let input: InputID
    /// The file and the circuit as they were when it was worked out.
    let settings: DataInputSettings
    let kept: TrackDefinition?
    /// The definition of a file that is imported, which the video takes as well.
    var imported: TrackDefinition?

    var undoWords: String {
        imported == nil ? CircuitChangeWording.undoIsThere : CircuitChangeWording.undoIsInBoth
    }
}

/// One that was made, whose sessions the Logbook goes on reading.
struct VideoCircuitChange {
    let id: UUID
    let done: String
    let undoWords: String
    /// What the status line said last of how far it is.
    var line: String?
}

extension EditorModel {
    func circuitRights(of id: InputID) -> VideoCircuitRights {
        guard let settings = project.input(id)?.dataSettings else {
            return VideoCircuitRights(laps: .own, knowsCircuit: false)
        }
        return VideoCircuitRights(
            of: settings, session: settings.logbookEntryID.flatMap(logbookEntry), knowsCircuit: circuit(for: id) != nil)
    }

    // MARK: - Save, and going back

    /// Saves what this file was given for its circuit, for the Logbook's sessions there and every video that follows
    /// them.
    func saveTrackDefinition(for id: InputID) {
        guard circuitRights(of: id).canSave, let match = circuit(for: id),
            let settings = project.input(id)?.dataSettings
        else { return }
        let fresh = TrackDefinition(beginning: match.circuit, configuration: settings.configuration)
        guard let kept = readable(fresh.id, title: fresh.title) else { return }
        switch CircuitSaving(settings, over: kept.definition, title: fresh.title, fresh: fresh) {
        case .nothing(let words): statusMessage = words
        case .question(let question):
            begin(
                VideoCircuitAsk(action: .save, question: question, input: id, settings: settings, kept: kept.definition)
            )
        }
    }

    /// Going back to the line and sectors the app came with for the circuit, or to none, as on its card; `nil` where
    /// they are those.
    func circuitReset(for id: InputID) -> CircuitQuestion? {
        guard let match = circuit(for: id), let key = trackKey(for: id) else { return nil }
        let definitions = KeptTrackDefinitions.shared
        return .resetting(
            key, title: CircuitKey.title(match.circuit.name, configuration: configuration(for: id)),
            kept: definitions.definition(id: key), shipped: LogbookModel.shared.shippedDefinition(key)
        ) { definitions.definition(id: CircuitKey.base(of: key))?.startFinish }
    }

    func resetTrackDefinition(for id: InputID) {
        guard circuitRights(of: id).canReset, let question = circuitReset(for: id),
            let settings = project.input(id)?.dataSettings,
            let kept = readable(question.change.key, title: question.change.title)
        else { return }
        begin(VideoCircuitAsk(action: .reset, question: question, input: id, settings: settings, kept: kept.definition))
    }

    /// What is kept for a circuit; `nil` where that is there and cannot be read, which is said.
    private func readable(_ key: String, title: String) -> (definition: TrackDefinition?, Void)? {
        do {
            return (try trackLibrary.definitionIfReadable(id: key), ())
        } catch {
            statusMessage = CircuitChangeWording.unreadable(title)
            return nil
        }
    }

    // MARK: - Import

    /// Reads someone else's definition, for this video and, where the app knows the place, for the circuit.
    func importTrackDefinition(for id: InputID) {
        guard circuitRights(of: id).importing != nil, let url = OpenPanels.chooseTrack() else { return }
        importTrackDefinition(from: url, for: id)
    }

    func importTrackDefinition(from url: URL, for id: InputID) {
        // Again, as the panel may have been up for long.
        guard let importing = circuitRights(of: id).importing, let settings = project.input(id)?.dataSettings else {
            statusMessage = CircuitChangeWording.askAgain
            return
        }
        let key = trackKey(for: id)
        guard let received = try? ReceivedDefinition(from: url) else {
            statusMessage = "\(url.lastPathComponent) is not a track definition that can be read."
            return
        }
        // As the library files it, whatever its case and punctuation: the name the sessions carry.
        let filed = received.filed(
            as: [key].compactMap(\.self) + AppLogbook.shared.entries().map(LogbookFilter.circuitKey)
                + trackLibrary.all().map(\.id))
        let title = filed.definition.title
        guard let kept = readable(filed.definition.id, title: title) else { return }
        func hereOnly(_ why: String) {
            takeImported(filed, for: id)
            statusMessage = ["Imported \(title) for this video only\(why).", filed.leftOut].compactMap(\.self)
                .joined(separator: " ")
        }
        switch CircuitImport(filed, named: url.lastPathComponent, at: key, kept: { _ in kept.definition }) {
        case .refused(let words): statusMessage = words
        case _ where importing == .videoOnly: hereOnly(", until the Logbook times its session")
        case .unknownPlace: hereOnly(", as the app does not know the place")
        case .nothingNew(let words):
            takeImported(filed, for: id)
            statusMessage = "Imported \(title) for this video. \(words)"
        case .question(var question, let isElsewhere):
            if isElsewhere {
                question.words =
                    "This video's file is moved there. Import keeps what is in the file for "
                    + "\(question.change.title) too."
            }
            question.say([filed.leftOut ?? ""])
            var ask = VideoCircuitAsk(
                action: .importFile, question: question, input: id, settings: settings, kept: kept.definition)
            ask.imported = forThisVideo(filed, settings)
            begin(ask)
        }
    }

    /// `received` as the video takes it: a file with no word of sectors leaves those it has.
    private func forThisVideo(_ received: ReceivedDefinition, _ settings: DataInputSettings) -> TrackDefinition {
        var definition = received.definition
        if !received.saysSectors { definition.sectors = settings.sectors }
        return definition
    }

    private func takeImported(_ received: ReceivedDefinition, for id: InputID) {
        guard let settings = project.input(id)?.dataSettings else { return }
        takeImported(forThisVideo(received, settings), for: id)
    }

    /// One step of the video's own Undo.
    private func takeImported(_ definition: TrackDefinition, for id: InputID) {
        let kept = trackLibrary.definition(id: definition.id)
        let recognised = circuit(for: id)?.circuit.id
        updateInput(id, name: "Import Track Definition") {
            $0.changeDataSettings { $0.takeImported(definition, kept: kept, recognised: recognised) }
        }
    }

    // MARK: - Asking, and doing it

    /// Finds what it does to the sessions there, and asks; or does it at once where it reaches none.
    private func begin(_ ask: VideoCircuitAsk) {
        let model = LogbookModel.shared
        if !model.hasLoaded { model.reload() }
        let looking = CircuitChangeWording.looking(at: ask.question.change.title)
        let notice = Task { [weak self] in
            try await Task.sleep(for: .milliseconds(500))
            self?.statusMessage = looking
        }
        laps.circuitAsking?.cancel()
        laps.circuitAsking = Task { [weak self] in
            var ask = ask
            let (question, isAsked) = await model.reachSaid(in: ask.question, inAVideo: true)
            notice.cancel()
            guard let self else { return }
            if statusMessage == looking { statusMessage = nil }
            guard !Task.isCancelled else { return }
            ask.question = question
            if isAsked { laps.circuitAsk = ask } else { await make(ask) }
        }
    }

    /// Whether the file, its rights and what is kept for the circuit are still those the question was about.
    private func isCurrent(_ ask: VideoCircuitAsk) -> Bool {
        let kept = try? trackLibrary.definitionIfReadable(id: ask.question.change.key)
        if circuitRights(of: ask.input).allows(ask.action), project.input(ask.input)?.dataSettings == ask.settings,
            kept == ask.kept
        {
            return true
        }
        statusMessage = CircuitChangeWording.askAgain
        return false
    }

    /// The circuit first, as a step of the Logbook's Undo; then, for a file that was imported, the video.
    func make(_ ask: VideoCircuitAsk) async {
        guard isCurrent(ask) else { return }
        let model = LogbookModel.shared
        let origin = CircuitTimingActivity.Origin(words: ask.question.doneFromVideo)
        let problem = await model.circuitRetimer.make(
            ask.question.change, name: ask.question.name, undo: model.windowUndo, from: origin)
        if let problem {
            statusMessage = problem.words
            return
        }
        // What was changed here meanwhile stays, and so does a file that follows its session now.
        if let imported = ask.imported, project.input(ask.input)?.dataSettings == ask.settings {
            takeImported(imported, for: ask.input)
        }
        laps.circuitSaid = VideoCircuitChange(id: origin.id, done: ask.question.done, undoWords: ask.undoWords)
        statusMessage = "\(ask.question.done) \(ask.undoWords)"
        sayCircuitChange()
    }

    func importForThisVideoOnly(_ ask: VideoCircuitAsk) {
        guard let imported = ask.imported, isCurrent(ask) else { return }
        takeImported(imported, for: ask.input)
        statusMessage = "Imported \(imported.title) for this video only."
    }

    /// How far reading the circuit's sessions again has come, and what it changed, as the Logbook's bar has it.
    func sayCircuitChange() {
        guard let said = laps.circuitSaid else { return }
        guard let activity = LogbookModel.shared.circuitRetimer.activity, activity.origin?.id == said.id else {
            // Undone in the Logbook, or another change is shown there: nothing more comes of this one here.
            laps.circuitSaid = nil
            if let line = said.line, statusMessage == line { statusMessage = nil }
            return
        }
        if let trouble = activity.trouble {
            laps.circuitSaid = nil
            statusMessage = trouble
        } else if activity.isReading {
            laps.circuitSaid?.line = activity.line
            statusMessage = activity.line
        } else {
            laps.circuitSaid = nil
            guard activity.total > 0 else { return }
            statusMessage = "\(said.done) \(activity.result) \(said.undoWords)"
        }
    }
}

extension View {
    /// Asks before the circuit of a file is changed from its video, saying which sessions that reaches.
    func asksAboutTheCircuit(of editor: EditorModel) -> some View {
        alert(
            editor.laps.circuitAsk?.question.title ?? "",
            isPresented: Binding(
                get: { editor.laps.circuitAsk != nil }, set: { if !$0 { editor.laps.circuitAsk = nil } }),
            presenting: editor.laps.circuitAsk
        ) { ask in
            let kind = ask.question.kind
            // Return does it where it only gives the circuit something, as on its card.
            if kind.returnCancels {
                Button(ask.question.answer, role: kind.isDestructive ? .destructive : nil) {
                    Task { await editor.make(ask) }
                }
            } else {
                Button(ask.question.answer) { Task { await editor.make(ask) } }.keyboardShortcut(.defaultAction)
            }
            if ask.imported != nil { Button("For This Video Only") { editor.importForThisVideoOnly(ask) } }
            if kind.returnCancels {
                Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
            } else {
                Button("Cancel", role: .cancel) {}
            }
        } message: { ask in
            Text(ask.question.words)
        }
    }
}
