import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - A session in runs, in the sheet (#1021)

extension StartFinishSheet {
    /// Laps round to one line, or runs from a start to a finish.
    func lapsOrRuns(_ editor: StartFinishEditor) -> some View {
        Picker(
            "Timing",
            selection: Binding(
                get: { editor.isInRuns },
                // Between those its file recorded, which are where the lines were; else where the driving suggests.
                set: { editor.time(inRuns: $0, suggested: basis?.fileRunLines ?? suggestedRuns?.lines) })
        ) {
            Text("Laps").tag(false)
            Text("Runs").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .disabled(isSaving)
        .help("Laps go round to the same line; runs go from a start to a finish somewhere else, as in an autocross")
        .accessibilityIdentifier("startFinish.timing")
    }

    @ViewBuilder func runsSections(_ editor: StartFinishEditor, _ trace: StartFinishTrace) -> some View {
        Section {
            Text("\(editor.runsInWords) Both lines are this session's alone.")
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("startFinish.runs")
            Button("Suggest from the Data") { suggestRuns(editor) }
                .disabled(suggestedRuns == nil)
                .help("Places the start where the runs set off, and the finish where they ended")
                .accessibilityIdentifier("startFinish.suggest")
            if let recorded = basis?.fileRunLines, editor.has(recorded) {
                note("These are the start and the finish the file recorded.")
                    .accessibilityIdentifier("startFinish.suggestion")
            } else if let suggestedRuns {
                if editor.has(suggestedRuns.lines) {
                    note(suggestedRuns.summary).accessibilityIdentifier("startFinish.suggestion")
                }
            } else {
                note("No run here sets off from a standstill, so there is no start or finish to suggest.")
                    .accessibilityIdentifier("startFinish.suggestion")
            }
        }
        position(of: .line, editor, trace)
        position(of: .finish, editor, trace)
    }

    @ViewBuilder private func position(
        of mark: StartFinishEditor.Selection, _ editor: StartFinishEditor, _ trace: StartFinishTrace
    ) -> some View {
        if let line = editor.mark(mark) {
            DisclosureGroup(
                isExpanded: Binding(
                    get: { showsPositionOf.contains(mark) },
                    set: { if $0 { showsPositionOf.insert(mark) } else { showsPositionOf.remove(mark) } })
            ) {
                fields(editor, trace, line: line, of: mark)
            } label: {
                Text("\(editor.title(of: mark)) Position")
                    .accessibilityIdentifier(mark == .finish ? "startFinish.finishFields" : "startFinish.fields")
            }
        }
    }

    private func suggestRuns(_ editor: StartFinishEditor) {
        problem = nil
        Task {
            // Typed before this was pressed, and still in its field: taken first, and not put on top of it.
            await typing.settle()
            guard let suggestedRuns, !editor.isClosed, !isSaving, !isFinishing else { return }
            editor.place(suggestedRuns.lines)
        }
    }

    // MARK: - Said before Done

    /// Before Done, what becomes of the session with these lines: how many runs, the best, and which have no time.
    func runsOutcome(_ editor: StartFinishEditor) -> String {
        guard editor.mark(.line) != nil else { return "Click the track to place the start." }
        guard editor.mark(.finish) != nil else { return "Click the track to place the finish." }
        let had = SessionTimes(of: entry)
        guard editor.hasChanged else { return "This session's runs stay as they are: \(had.words)." }
        guard isCounted, let preview, let runs = preview.runs else { return "Timing the runs…" }
        guard runs.count >= 1 else { return "The car does not set off across this start, so there would be no runs." }
        guard givesAFinishedRun else { return "No run goes from this start to this finish, so none would have a time." }
        return [
            "This session: \(had.words(changingTo: preview.times)).", runs.unfinishedWords, runs.lost.wordsOnceLost,
        ]
        .compactMap(\.self).joined(separator: " ")
    }

    /// Whether there is a time to keep.
    var givesAFinishedRun: Bool { (preview?.runs?.finished ?? 0) >= 1 }

    // MARK: - Where the slider goes

    /// Has the slider go along the best lap as the session is, or along the best run and a little either side, where the
    /// lines belong; else along the whole drive. It stays there while they are moved.
    func setStretch() async {
        guard let basis, let trace, let editor, let drive = trace.session.timeRange else { return }
        let (lines, isInRuns) = (editor.runLines, editor.isInRuns)
        let best = await Task.detached { () -> ClosedRange<Double>? in
            let session = isInRuns ? lines.map(basis.file.timed(between:)) : basis.session
            guard let session, session.laps.areRuns == isInRuns, let best = LapDeltas.sessionBest(in: session),
                let end = best.end, end > best.start
            else { return nil }
            return best.start...end
        }.value
        guard editor.isInRuns == isInRuns else { return }
        let around = best.map { ($0.lowerBound - Self.besideARun...$0.upperBound + Self.besideARun).clamped(to: drive) }
        stretch = (isInRuns ? around : best) ?? drive
        isLapShown = !isInRuns && best != nil
        position = stretch.lowerBound
    }

    /// How far before the start and past the finish of a run the slider goes, seconds.
    private static let besideARun = 10.0
}
