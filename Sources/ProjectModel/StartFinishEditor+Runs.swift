import Foundation

/// A session timed in runs, from a start to a finish, in **Start/Finish and Sectors…** (#1021). Both lines are the
/// session's alone, as the course they make is: nothing here reaches its circuit, and runs are not divided here.
extension StartFinishEditor {
    public var isInRuns: Bool { state.isInRuns }

    /// What Done times the session in runs between; `nil` in laps, and until both lines are placed.
    public var runLines: RunLines? {
        guard state.isInRuns, let start = state.start, let finish = state.finish else { return nil }
        return RunLines(start: start, finish: finish)
    }

    /// What a run is between its lines: with both in one place it is a loop, and not a mistake.
    public var runsInWords: String {
        runLines?.isLoop == true
            ? "The start and the finish are the same line, so each run is a loop: from the line back to it."
            : "Each run goes from the start to the finish."
    }

    /// Whether the lines are those the driving suggested, neither of them moved.
    public func has(_ lines: RunLines?) -> Bool { lines != nil && runLines == lines }

    /// Has the session timed in runs, or in laps again. Runs begin between the lines they had, else `suggested`, both in
    /// the one step; with neither there is nothing on the map until it is clicked. Laps are then what the session had
    /// before, else the file's or by the circuit's line; where there are none of those, the driver chooses.
    public func time(inRuns: Bool, suggested: RunLines? = nil) {
        guard inRuns != state.isInRuns else { return }
        var next = state
        next.isInRuns = inRuns
        if inRuns, next.start == nil, next.finish == nil {
            (next.start, next.finish) = (suggested?.start, suggested?.finish)
        }
        if !inRuns, next.choice == nil { next.choice = lapsToBeginWith }
        change(inRuns ? "Time in Runs" : "Time in Laps", to: next)
        selectOneThereIs()
    }

    private var lapsToBeginWith: Choice? {
        // One that nothing timed when the sheet opened is left to the driver, as it is there.
        guard opened.isInRuns else { return nil }
        return hasFileLaps ? .file : circuitLine == nil ? nil : .circuit
    }

    /// Puts both lines where the driving suggests them: **Suggest from the Data**.
    public func place(_ lines: RunLines) {
        guard state.isInRuns else { return }
        var next = state
        (next.start, next.finish) = (lines.start, lines.finish)
        change("Suggest Start and Finish", to: next)
        selected = .line
    }

    /// The line a click on the track places: one there is none of yet, the start first, else the one last chosen.
    public var nextPlaced: Selection {
        if state.start == nil { return .line }
        return state.finish == nil || selected == .finish ? .finish : .line
    }

    /// Puts the start or the finish at `line`'s place and heading, as wide as it was.
    public func place(_ line: LapLineSpec, as mark: Selection) {
        guard state.isInRuns, mark == .line || mark == .finish else { return }
        var placed = line.leavingOut(0)
        if let now = self.mark(mark) {
            placed.halfWidthMeters = now.halfWidthMeters
            placed.headingToleranceDegrees = now.headingToleranceDegrees
        }
        guard let next = having(placed, as: mark) else { return }
        change("Place \(title(of: mark))", to: next)
        selected = mark
    }

    /// A click on the start or the finish while the other is not placed puts that one there too, which is a loop. With
    /// both there, and in laps, a click only has the arrow keys move what it was on.
    public func click(on mark: Selection) {
        selected = mark
        guard state.isInRuns, let line = self.mark(mark), self.mark(nextPlaced) == nil else { return }
        place(line, as: nextPlaced)
    }

    /// The state with the start or the finish at `line`; `nil` in laps, and for a gate.
    func having(_ line: LapLineSpec, as mark: Selection) -> State? {
        guard state.isInRuns else { return nil }
        var next = state
        switch mark {
        case .line: next.start = line
        case .finish: next.finish = line
        case .gate: return nil
        }
        return next
    }

    /// A field of the line, or in runs of the start or the finish, changed, or it was moved by the arrow keys.
    public func set(_ line: LapLineSpec, as mark: Selection, name: String) {
        if let next = having(line, as: mark) {
            change(name, to: next)
        } else if mark == .line {
            set(line, name: name)
        }
    }

    /// What is written beside a line of runs on the map; in a loop, whose two lines are in one place, once for both.
    public func nameOnMap(of mark: Selection) -> String? {
        guard state.isInRuns else { return nil }
        guard runLines?.isLoop == true else { return title(of: mark) }
        return mark == .line ? "Start and Finish" : nil
    }

    /// What a line is called, in the names of Undo's steps.
    public func title(of mark: Selection) -> String {
        switch mark {
        case .line: state.isInRuns ? "Start" : "Start/Finish"
        case .finish: "Finish"
        case .gate: "Gate"
        }
    }
}
