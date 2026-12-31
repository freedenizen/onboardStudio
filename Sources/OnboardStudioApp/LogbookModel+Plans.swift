import AppKit
import ProjectModel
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

    /// The circuit and configuration a plan is kept under, by name.
    func planTitle(_ circuitKey: String) -> String? {
        guard let circuit = CircuitCatalog.circuit(id: CircuitKey.base(of: circuitKey)) else { return nil }
        return trackDefinitions.first { $0.id == circuitKey }?.title
            ?? CircuitKey.title(circuit.name, configuration: CircuitKey.configuration(of: circuitKey))
    }

    /// Writes the circuit's plan — none takes it away — as one step of `undo`: the Logbook window's for the card, the
    /// Coaching window's or its video's for a plan changed there, which is a step of the Logbook window's too (#543).
    func savePlan(_ plan: NextSessionPlan?, for circuitKey: String, name: String, undo: UndoManager?) throws {
        var undos = [undo, windowUndo].compactMap(\.self)
        if undos.count == 2, undos[0] === undos[1] { undos.removeLast() }
        try changePlan(plan, for: circuitKey, name: name, undos: undos, by: nil)
    }

    /// `by` is the undo manager that is taking a change back, or making it again.
    private func changePlan(
        _ plan: NextSessionPlan?, for circuitKey: String, name: String, undos: [UndoManager], by undoing: UndoManager?
    ) throws {
        guard let circuit = CircuitCatalog.circuit(id: CircuitKey.base(of: circuitKey)) else { return }
        let configuration = CircuitKey.configuration(of: circuitKey)
        // As it is kept, not as it was last shown: the Coaching window can be open before the Logbook is read.
        let before = TrackLibrary.app.definition(id: circuitKey)?.plan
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
        planSteps.record(at: circuitKey, name: name, in: undos, by: undoing) { [weak self] undos, undoing in
            try? self?.changePlan(before, for: circuitKey, name: name, undos: undos, by: undoing)
        }
    }
}

/// What Undo holds of the changes of circuits' plans (#937).
///
/// A plan changed in the Coaching window is a step there and in the Logbook window, whose card shows it. Taken back in
/// one it is gone from the other: taking it back a second time would write over what was changed since. For the same
/// reason a step goes once a later change of that circuit's plan was made where the step's window has no part in it.
@MainActor final class PlanSteps {
    /// Puts the plan back as it was before the step, as a step of these undo managers, at the hands of the last one.
    typealias TakeBack = @MainActor ([UndoManager], UndoManager) -> Void

    /// One change, which each undo manager that has it holds as its target.
    private final class Step {
        let circuitKey: String
        /// Registered by an Undo, so a Redo.
        let isRedo: Bool
        let undos: NSHashTable<UndoManager> = .weakObjects()
        /// Those where nothing else is in the step's group: only there is the document's count put right.
        let alone: NSHashTable<UndoManager> = .weakObjects()

        init(circuitKey: String, isRedo: Bool) {
            self.circuitKey = circuitKey
            self.isRedo = isRedo
        }
    }

    /// Only those an undo manager still has.
    private let steps: NSHashTable<Step> = .weakObjects()
    /// The step being taken back or made again.
    private var running: Step?

    /// `undos` are the managers of the windows the change can be taken back in; `undoing` the one that is making it.
    func record(
        at circuitKey: String, name: String, in undos: [UndoManager], by undoing: UndoManager?,
        takeBack: @escaping TakeBack
    ) {
        // An Undo leaves its Redo where it was chosen. A change is one for all of them, and so is a change made again,
        // but for a window with something of its own to redo: a new step there would take that away.
        let isRedo = undoing?.isUndoing == true
        let targets = undos.filter { $0 === undoing || !isRedo && (undoing == nil || !$0.canRedo) }
        for step in steps.allObjects where step.circuitKey == circuitKey && (!isRedo || step.isRedo) {
            drop(step, keeping: targets)
        }
        guard !targets.isEmpty else { return }
        let step = Step(circuitKey: circuitKey, isRedo: isRedo)
        steps.add(step)
        // Every one the change belongs to, for the change made again to be a step of.
        let all = undos.map { WeakUndo(undo: $0) }
        for undo in targets where undo.isUndoRegistrationEnabled {
            step.undos.add(undo)
            let isAlone = register(in: undo) {
                undo.registerUndo(withTarget: step) { [weak self, weak undo, step] _ in
                    MainActor.assumeIsolated {
                        guard let self, let undo else { return }
                        if step.alone.contains(undo) { self.countBack(undo) }
                        self.drop(step, keeping: [undo])
                        self.running = step
                        defer { self.running = nil }
                        takeBack(all.compactMap(\.undo), undo)
                    }
                }
                undo.setActionName(name)
            }
            if isAlone { step.alone.add(undo) }
        }
    }

    // MARK: - The video whose Undo it is

    /// Makes the step, in a group of its own when that can be; returns whether it is alone in it.
    ///
    /// A plan is no part of the video whose Undo it is a step of, and nothing in the video is to be saved for it. But
    /// AppKit counts each group as one change of the document, and it is counted back. That is right only for a group
    /// that holds the step and nothing else: one with an edit of the video in it is a change to save, and stays one.
    private func register(in undo: UndoManager, _ make: () -> Void) -> Bool {
        if undo.isUndoing || undo.isRedoing {
            // In the group AppKit makes in place of the one taken back, which holds what that one did.
            make()
            return running?.alone.contains(undo) == true
        }
        // Something else has begun a group, and may have a change in it.
        guard undo.groupingLevel == 0 else {
            make()
            return false
        }
        let groupsByEvent = undo.groupsByEvent
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        make()
        undo.endUndoGrouping()
        undo.groupsByEvent = groupsByEvent
        Self.document(of: undo)?.updateChangeCount(.changeUndone)
        return true
    }

    /// Counts back an Undo or a Redo that is running, as soon as AppKit has counted it.
    private func countBack(_ undo: UndoManager) {
        guard let document = Self.document(of: undo) else { return }
        let counted: Notification.Name = undo.isUndoing ? .NSUndoManagerDidUndoChange : .NSUndoManagerDidRedoChange
        // Not `.changeDone`, a new change: after an Undo past the save it says the saved state is out of reach.
        let back: NSDocument.ChangeType = undo.isUndoing ? .changeRedone : .changeUndone
        let hearing = Hearing()
        hearing.observer = NotificationCenter.default.addObserver(forName: counted, object: undo, queue: nil) {
            [weak document] _ in
            MainActor.assumeIsolated {
                hearing.observer.map(NotificationCenter.default.removeObserver)
                hearing.observer = nil
                document?.updateChangeCount(back)
            }
        }
    }

    @MainActor private final class Hearing { var observer: (any NSObjectProtocol)? }

    private static func document(of undo: UndoManager) -> NSDocument? {
        NSDocumentController.shared.documents.first { $0.undoManager === undo }
    }

    /// Takes the step out of every undo manager but `kept`.
    private func drop(_ step: Step, keeping kept: [UndoManager]) {
        for undo in step.undos.allObjects where !kept.contains(where: { $0 === undo }) {
            undo.removeAllActions(withTarget: step)
            step.undos.remove(undo)
        }
        // Nobody is told of steps dropped, and Edit ▸ Undo may have been named for them.
        UndoMenuState.shared.scheduleRefresh()
    }

    private struct WeakUndo { weak var undo: UndoManager? }
}
