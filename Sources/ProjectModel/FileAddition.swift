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
/// undo of that other step, which restores a project from before the follow-up. So is a follow-up
/// after a save: folded, the step's undo would read as back to the saved file when it is not. And
/// an action that registered no step — a project made before its window had an undo manager —
/// folds nothing: its follow-ups are the steps that mark the document edited.
///
/// Steps are counted by the document: one for every change it registers with the undo manager,
/// Undo's and Redo's included, and none for a change made with no undo manager — bookkeeping, or a
/// follow-up folded in. One action is counted from its start to its end (`begin`, `end`), which
/// nest: dropping a video and a data file together adds each through its own adder, all of it one
/// event and so one step of the undo manager, and the addition is stamped with the count once the
/// outermost action ends.
///
/// A video's crop to fill the frame is never folded (#705): Edit ▸ Undo Fill the Frame puts the
/// bars back at once. The editor applies it after the data file's follow-ups, as a step of its own.
public struct FileAddition: Sendable, Equatable {
    /// Where the document stood: its count of steps of Undo and of saves.
    public struct Mark: Sendable, Equatable {
        public var step: Int
        public var saves: Int

        public init(step: Int, saves: Int) {
            self.step = step
            self.saves = saves
        }
    }

    /// Where the document stood once the action that added `inputs` ended; `nil` before any has,
    /// while one is still going on, and when it registered no step.
    public private(set) var mark: Mark?
    /// The name of the step the action registered last: what Edit ▸ Undo reads while it is the
    /// latest.
    public private(set) var name: String?
    public private(set) var inputs: Set<InputID> = []
    /// Whether the action added a data file. Only then is it one step with what follows.
    public private(set) var bringsData = false
    private var depth = 0
    private var start: Mark?

    public init() {}

    /// An action that adds files begins, the document at `mark`. The outermost one starts a new
    /// addition.
    public mutating func begin(at mark: Mark) {
        if depth == 0 {
            self = FileAddition()
            start = mark
        }
        depth += 1
    }

    /// The action added `id`.
    public mutating func added(_ id: InputID, isData: Bool) {
        inputs.insert(id)
        if isData { bringsData = true }
    }

    /// The action ends, the document at `mark`, its last step named `name`.
    public mutating func end(at mark: Mark, name: String) {
        depth = max(0, depth - 1)
        guard depth == 0 else { return }
        // A step was registered, and nothing was saved meanwhile.
        guard !inputs.isEmpty, let start, mark.step > start.step, mark.saves == start.saves else {
            self.mark = nil
            return
        }
        self.mark = mark
        self.name = name
    }

    /// Whether what the app does by itself to `ids` now, with the document at `mark`, is part of
    /// the step that added them: that step is still the latest, nothing was saved since, it added
    /// every one of them, and it brought a data file.
    public func takesIn(_ ids: some Sequence<InputID>, at mark: Mark) -> Bool {
        guard depth == 0, bringsData, let own = self.mark, own == mark else { return false }
        var any = false
        for id in ids {
            guard inputs.contains(id) else { return false }
            any = true
        }
        return any
    }
}
