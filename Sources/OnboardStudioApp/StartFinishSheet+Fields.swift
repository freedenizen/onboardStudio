import ProjectModel
import SwiftUI

// MARK: - The line, typed

extension StartFinishSheet {
    /// The numbers of the line, or in runs of the start or the finish.
    @ViewBuilder func fields(
        _ editor: StartFinishEditor, _ trace: StartFinishTrace, line: LapLineSpec, of mark: StartFinishEditor.Selection
    ) -> some View {
        NumberField(
            "Latitude", value: field(editor, line, mark, \.latitude), fractionDigits: 6...6, step: 0.00001,
            range: -90...90
        )
        .accessibilityIdentifier(mark == .finish ? "startFinish.finish.latitude" : "startFinish.latitude")
        NumberField(
            "Longitude", value: field(editor, line, mark, \.longitude), fractionDigits: 6...6, step: 0.00001,
            range: -180...180)
        NumberField(
            "Heading, degrees", value: heading(editor, trace, line, mark), fractionDigits: 0...0, range: 0...360
        )
        .help("The way the car goes across the line, clockwise from north")
        NumberField(
            "Half width, metres", value: field(editor, line, mark, \.halfWidthMeters), fractionDigits: 0...1,
            range: 1...500
        )
        .help("How far to either side of the line's middle the car may cross it")
        NumberField(
            "Heading tolerance, degrees", value: field(editor, line, mark, \.headingToleranceDegrees),
            fractionDigits: 0...0, range: 5...180
        )
        .help("How far off the heading the car may cross the line and be counted")
        if !editor.isInRuns {
            Stepper(
                "Ignore first crossings: \(line.ignoreFirstCrossings)",
                value: Binding(
                    get: { line.ignoreFirstCrossings },
                    set: { count in edit(editor, line, .line) { $0.ignoreFirstCrossings = max(0, count) } }), in: 0...10
            )
            .help("Crossings before the first lap that counts, such as a warm-up lap's")
            note(whoseLine(editor))
        }
    }

    private func field(
        _ editor: StartFinishEditor, _ line: LapLineSpec, _ mark: StartFinishEditor.Selection,
        _ keyPath: WritableKeyPath<LapLineSpec, Double>
    ) -> Binding<Double> {
        Binding(
            get: { line[keyPath: keyPath] }, set: { value in edit(editor, line, mark) { $0[keyPath: keyPath] = value } }
        )
    }

    /// The heading it has, or the way the track runs there when it has none.
    private func heading(
        _ editor: StartFinishEditor, _ trace: StartFinishTrace, _ line: LapLineSpec,
        _ mark: StartFinishEditor.Selection
    ) -> Binding<Double> {
        Binding(
            get: { line.headingDegrees ?? trace.heading(of: line) },
            set: { value in edit(editor, line, mark) { $0.headingDegrees = value } })
    }

    private func edit(
        _ editor: StartFinishEditor, _ line: LapLineSpec, _ mark: StartFinishEditor.Selection,
        _ change: (inout LapLineSpec) -> Void
    ) {
        var changed = line
        change(&changed)
        if changed != line { editor.set(changed, as: mark, name: "Change \(editor.title(of: mark))") }
    }
}
