import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - The circuit's line, moved in the sheet (#934)

extension StartFinishSheet {
    /// A line can be kept for the circuit: one the app knows, as for a plan.
    var knowsCircuit: Bool { entry.circuitID.map(LogbookModel.canPlan) ?? false }

    /// Beneath the choice: whose a line placed now is, the session's own line for the circuit, and what moving the
    /// circuit's comes with.
    @ViewBuilder func circuitRows(_ editor: StartFinishEditor) -> some View {
        if let words = editor.wordsBeforePlacing {
            note(words).accessibilityIdentifier("startFinish.placing")
        }
        if editor.canUseOwnForCircuit {
            Button("Use This Line for the Circuit") { editor.useOwnForCircuit() }
                .help("Has the circuit's line be where this one is, for every session timed by it")
                .accessibilityIdentifier("startFinish.useForCircuit")
        }
        if let words = circuitWords(editor) {
            note(words).accessibilityIdentifier("startFinish.circuitNote")
        }
    }

    /// Whose the moved line is, where that needs saying, and the turns that keep their numbers.
    private func circuitWords(_ editor: StartFinishEditor) -> String? {
        guard editor.circuitEdit != nil else { return nil }
        var words: [String] = []
        if editor.givesConfigurationItsLine, let configuration = editor.movedConfiguration {
            words.append("Kept for \(configuration). The usual layout's stays where it is.")
        }
        if let reached, reached.edit == editor.circuitEdit { words += reached.pinWords }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Whose line a number typed under Position is of.
    func whoseLine(_ editor: StartFinishEditor) -> String {
        if let placing = editor.wordsBeforePlacing { return placing }
        guard editor.choiceOfNextChange == .circuit else {
            return editor.choice == .own
                ? "This line is this session's alone." : "Any change here gives the session a line of its own."
        }
        return "A change here moves the circuit's line, for every session timed by it. The crossings left out are this "
            + "session's alone."
    }

    /// Before Done, what it does to the circuit's other sessions; `nil` where the circuit stays as it is.
    var others: String? {
        guard let edit = editor?.circuitEdit else { return nil }
        if let reached, reached.edit == edit { return reached.words }
        let count = looking()
        return count > 0
            ? "Looking at \(count) other session\(count == 1 ? "" : "s") here…" : "Counting the other sessions here…"
    }

    var isReachKnown: Bool { editor?.circuitEdit == reached?.edit }

    /// Works out what the circuit's line and sectors do as they are; one dragged on meanwhile cancels this.
    func count() async {
        guard let editor, let basis, let edit = editor.circuitEdit else {
            reached = nil
            return
        }
        // Not for every step of a drag.
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled, let change = circuitChange(edit, editor.movedConfiguration, nil) else { return }
        let made = await reach(change, basis)
        if !Task.isCancelled { reached = made }
    }
}

// MARK: - The way in

extension StartFinishRequest {
    /// What it is called in the menus, on the session and on its circuit's card.
    static let title = "Start/Finish and Sectors…"
    /// On a session an import found no laps in.
    static let importTitle = "Set Start/Finish…"

    /// Ready to place a line for `entry`, which nothing times.
    init(placingFor entry: LogbookEntry) {
        let choice = entry.placing(knowsCircuit: entry.circuitID.map(LogbookModel.canPlan) ?? false) {
            TrackLibrary.app.definition(id: $0)?.startFinish
        }
        self.init(entry: entry, choosing: choice)
    }
}

extension LogbookModel {
    func showStartFinishNext() {
        if let next = startFinishNext { (startFinish, startFinishNext) = (next, nil) }
    }

    /// The session an import added, as it is now, where nothing has timed it and a line can; `nil` for one with laps.
    func untimed(_ added: LogbookEntry) -> LogbookEntry? {
        let now = entry(id: added.id) ?? added
        return now.needsLine ? now : nil
    }
}

extension LogbookWindow {
    func startFinishSheet(_ request: StartFinishRequest) -> some View {
        StartFinishSheet(
            request: request, load: { await model.timingBasis(of: request.id) },
            save: { timing, change, name in
                if let change {
                    return await model.make(change, from: request.id, by: timing, name: name, undo: undoManager)
                }
                guard let timing else { return nil }
                return await model.retime(request.id, by: timing, name: name, undo: undoManager)
            },
            saveRuns: { lines, name in
                await model.timeInRuns(request.id, between: lines, name: name, undo: undoManager)
            },
            circuitChange: { model.circuitChange(of: request.entry, to: $0, configuration: $1, reach: $2) },
            reach: { await model.reach(of: $0, from: request.id, basis: $1) },
            clips: { model.clips(of: request.entry) }, looking: { model.circuitRetimer.looking })
    }
}
