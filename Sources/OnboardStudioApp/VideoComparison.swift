import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// What a video compares its laps with, set where it is drawn (#937): beside each object that draws it, in the debrief's
// sheet and with the corner clips. It is the video's own, so that trying another lap somewhere else changes no video.

extension EditorModel {
    /// What the laps of the data file `id` are compared with: the session's best where nothing has been chosen. `nil`
    /// where the video compares another file's laps, as it has one comparison.
    func comparison(of id: InputID) -> CoachingSettings? {
        guard let chosen = project.coaching, project.input(chosen.dataInputID) != nil else {
            return CoachingSettings(dataInputID: id)
        }
        return chosen.dataInputID == id ? chosen : nil
    }

    /// Changes it, one step of Undo. Where the video compares another file's laps it compares this one's from then on.
    func changeComparison(of id: InputID, name: String, _ change: (inout CoachingSettings) -> Void = { _ in }) {
        var settings = comparison(of: id) ?? CoachingSettings(dataInputID: id)
        change(&settings)
        guard settings != project.coaching else { return }
        edit(name) { $0.coaching = settings }
    }

    /// A file just added that has proved to be the session `entry` begins with its choices, as part of being added. Only
    /// once it has the session's laps, whose numbers those go by.
    func beginComparison(of id: InputID, from entry: LogbookEntry) {
        guard let settings = project.input(id)?.dataSettings, settings.logbookEntryID == entry.id,
            settings.followsLogbookLaps, lapSetup(ofSession: entry.id) != nil
        else { return }
        edit("Change Comparison") { $0.beginComparison(of: id, from: entry) }
    }

    /// Whether what has loaded is read against the comparison in force, so that an export draws that one. A video that
    /// failed to load says so itself, and is not waited for.
    var comparisonIsRead: Bool { loaded?.project.coaching == project.coaching || errorMessage != nil }

    /// The data file whose laps the debrief and the corner clips are of (`ProjectCompiler.coachingLap(in:)`).
    var fileOfCoachingExports: InputID? {
        project.dataInputs.first { input in
            sessions[input.id].map { $0[.distance] != nil && !CoachingContent.completeLaps(of: $0).isEmpty } ?? false
        }?.id
    }

    /// The lap those are of when none is chosen.
    func lapOfCoachingExports(of id: InputID, among laps: [Lap]) -> Lap? {
        let compared = ProjectCompiler.lapWithoutAChoice(for: id, in: project)
        return laps.first { $0.number == compared } ?? laps.first
    }
}

/// The comparison beside an object that draws it.
struct VideoComparisonSection: View {
    let editor: EditorModel
    let file: InputID

    var body: some View {
        Section("Compared With") {
            VideoComparisonControls(editor: editor, file: file)
            if editor.comparison(of: file) != nil {
                Text(
                    "The whole video compares with this lap: its corner callouts, track maps, graph ghosts and exports."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// What the laps of a data file are compared with in the video, and for the exports of one lap, which.
struct VideoComparisonControls: View {
    let editor: EditorModel
    let file: InputID
    var choosesLap = false

    var body: some View {
        if let input = editor.project.input(file) {
            if let settings = editor.comparison(of: file) {
                controls(input, settings)
                    // A video opened on its own has not read the Logbook, whose sessions are offered here.
                    .task { LogbookModel.shared.loadIfNeeded() }
            } else {
                anotherFile(input)
            }
        }
    }

    @ViewBuilder private func controls(_ input: Input, _ settings: CoachingSettings) -> some View {
        let laps = editor.sessions[file].map(CoachingContent.completeLaps) ?? []
        if choosesLap { lapPicker(laps, settings) }
        ComparedWithPicker(
            source: ProjectCoachingSource(editor: editor, of: file), input: input, laps: laps,
            reference: Binding(
                get: { settings.reference },
                set: { reference in
                    editor.changeComparison(of: file, name: "Change Comparison") { $0.reference = reference }
                }),
            leavingOut: choosesLap ? settings.lap : nil
        )
        .accessibilityIdentifier("comparison.reference")
        LineUpByPositionToggle(
            reference: settings.reference,
            isOn: Binding(
                get: { settings.alignByPosition },
                set: { byPosition in
                    editor.changeComparison(of: file, name: "Change Comparison Line-Up") {
                        $0.alignByPosition = byPosition
                    }
                })
        )
        .accessibilityIdentifier("comparison.alignByPosition")
    }

    private func lapPicker(_ laps: [Lap], _ settings: CoachingSettings) -> some View {
        let chosen = settings.lap.flatMap { number in laps.first { $0.number == number } }
        let automatic = editor.lapOfCoachingExports(of: file, among: laps)
        return Picker(
            laps.noun,
            selection: Binding(
                // A lap that is not there any more is read as none chosen.
                get: { chosen?.number },
                set: { lap in editor.changeComparison(of: file, name: "Change Lap to Export") { $0.lap = lap } })
        ) {
            Text(automatic.map { "Automatic (\($0.title))" } ?? "Automatic").tag(Int?.none)
            ForEach(laps, id: \.number) { Text(CoachingContent.lapTitle($0)).tag(Int?.some($0.number)) }
        }
        .accessibilityIdentifier("comparison.lap")
    }

    /// The video compares another file's laps, and this one's are read against their own best.
    @ViewBuilder private func anotherFile(_ input: Input) -> some View {
        let other = editor.project.coaching.flatMap { editor.project.input($0.dataInputID) }?.label ?? "another file"
        // The video keeps those of one file.
        let marks =
            editor.project.coaching?.hasMarks == true
            ? " The traffic marked and the laps left out on it in this video go." : ""
        Text(
            "This video compares the laps of “\(other)”, and those of “\(input.label)” with their own best lap. "
                + "Change over to choose here: “\(other)” is then compared with its own best lap.\(marks)"
        )
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("comparison.otherFile")
        Button("Compare This File’s Laps") { editor.changeComparison(of: file, name: "Change Compared File") }
            .accessibilityIdentifier("comparison.changeOver")
    }
}
