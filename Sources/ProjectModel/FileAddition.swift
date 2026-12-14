import Foundation

/// The files one action of the user's added to a project, and the step of Undo that added them
/// (#867): what the app then does to them by itself, once they have loaded, is part of that step.
///
/// One dropped data file was three steps of Edit ▸ Undo — *Auto-Sync by Motion*, *Apply Track
/// Definition*, *Add Data* — two of them named for things the user never chose. The definition, the
/// sync and the rest arrive after the file has loaded, a run of the run loop or many later, so they
/// cannot join the step by being registered with it. They are **folded into it** instead: applied
/// with no step of their own while the step that added the file is still the latest. Undo restores
/// the project as it was before the file, which takes the file out with everything it brought; the
/// redo that Undo registers is the project as it was just before, so Redo puts all of it back.
///
/// Once anything else has become a step — an edit, an Undo, a Redo — a follow-up that arrives is a
/// step of its own, named as it always was. Folding it then would leave it to be lost by the
/// undo of that other step, which restores a project from before the follow-up.
///
/// Steps are counted by the document: one for every change it registers with the undo manager,
/// Undo's and Redo's included, and none for a change made with no undo manager — bookkeeping, or a
/// follow-up folded in. One action is counted from its start to its end (`begin`, `end`), which
/// nest: dropping a video and a data file together adds each through its own adder, all of it one
/// event and so one step of the undo manager, and the addition is stamped with the count once the
/// outermost action ends.
public struct FileAddition: Sendable, Equatable {
    /// The count of steps once the action that added `inputs` ended; `nil` before any has, and
    /// while one is still going on.
    public private(set) var step: Int?
    public private(set) var inputs: Set<InputID> = []
    /// Whether the action added a data file. Only then is it one step with what follows: a video
    /// added by itself keeps its crop to fill the frame as a step of its own (#705).
    public private(set) var bringsData = false
    private var depth = 0

    public init() {}

    /// An action that adds files begins. The outermost one starts a new addition.
    public mutating func begin() {
        if depth == 0 { self = FileAddition() }
        depth += 1
    }

    /// The action added `id`.
    public mutating func added(_ id: InputID, isData: Bool) {
        inputs.insert(id)
        if isData { bringsData = true }
    }

    /// The action ends, with the document's count of steps at `step`.
    public mutating func end(atStep step: Int) {
        depth = max(0, depth - 1)
        if depth == 0 { self.step = inputs.isEmpty ? nil : step }
    }

    /// Whether what the app does by itself to `ids` now, with the document's count at `step`, is
    /// part of the step that added them: that step is still the latest, it added every one of
    /// them, and it brought a data file.
    public func takesIn(_ ids: some Sequence<InputID>, atStep step: Int) -> Bool {
        guard depth == 0, bringsData, let own = self.step, own == step else { return false }
        var any = false
        for id in ids {
            guard inputs.contains(id) else { return false }
            any = true
        }
        return any
    }
}
