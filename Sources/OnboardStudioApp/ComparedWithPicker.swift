import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// What a lap is compared with, chosen the same way for the Coaching window and for a video (#937): the session's own laps,
/// those of a video's other data files, and the Logbook's sessions at the circuit.
struct ComparedWithPicker: View {
    let source: any CoachingSource
    let input: Input
    /// The complete laps of `input`.
    let laps: [Lap]
    @Binding var reference: CoachingSettings.Reference
    /// The lap being read, which is not compared with itself.
    var leavingOut: Int?
    var lapTitle: @MainActor (Lap) -> String = { CoachingContent.lapTitle($0) }

    var body: some View {
        Picker("Compared with", selection: $reference) {
            Section("This session") {
                // A run's course ends at the finish: there is no rolling lap to offer (#552).
                ForEach(CoachingSettings.Reference.sessionLaps(runs: laps.areRuns), id: \.self) { reference in
                    reference.sessionLapChoice
                }
                ForEach(laps.filter { $0.number != leavingOut || reference == .lap($0.number) }, id: \.number) { lap in
                    Text(lapTitle(lap)).tag(CoachingSettings.Reference.lap(lap.number))
                }
                if let lost { Text(lost).tag(reference) }
            }
            if let editor = source.ownVideo {
                ForEach(editor.project.dataInputs.filter { $0.id != input.id }) { other in
                    if let session = editor.sessions[other.id] {
                        Section(other.label) {
                            ForEach(CoachingContent.completeLaps(of: session), id: \.number) { lap in
                                Text(CoachingContent.lapTitle(lap))
                                    .tag(
                                        CoachingSettings.Reference.otherInput(dataInputID: other.id, lap: lap.number))
                            }
                        }
                    }
                }
            }
            logbookChoices
        }
        // The words beside it are not the pop-up's own name to every tool (#1028).
        .accessibilityLabel("Compared with")
    }

    /// The row of a lap chosen before that is not there now, so that the pop-up does not go blank; `nil` where it is.
    var lost: String? {
        switch reference {
        case .lap(let number):
            // Still being read, the file says nothing yet.
            guard source.session != nil else { return "Lap \(number)" }
            return laps.contains { $0.number == number } ? nil : "Lap \(number), which is not in the file"
        case .otherInput(let id, let number):
            guard let editor = source.ownVideo, editor.project.input(id) != nil else {
                return "Lap \(number) of a file that is not here"
            }
            guard let session = editor.sessions[id] else { return "Lap \(number) of another file" }
            return CoachingContent.completeLaps(of: session).contains { $0.number == number }
                ? nil : "Lap \(number), which is not in the other file"
        default: return nil
        }
    }

    /// The logbook's sessions at this circuit (#352): the personal best and the last visit first,
    /// then every one by date and car, and the one chosen whatever it is. Nothing when there is none.
    @ViewBuilder private var logbookChoices: some View {
        // Read as the window opens, which may be after this is first asked for.
        let entries = LogbookModel.shared.hasLoaded ? LogbookModel.shared.entries : nil
        // The session being coached, when the logbook has it: what the others are to it (#661).
        let own = source.ownContentHash.flatMap { hash in entries?.first { $0.file.contentHash == hash } }
        // Laps from the Logbook have its numbers, which then stand for the same laps in the video (#934).
        let followsLaps = input.dataSettings?.followsLogbookLaps == true
        let choices = LogbookReferences.choices(
            among: candidates, for: own, stored: reference, entries: entries,
            inVideo: source.ownVideo != nil && !followsLaps)
        if !choices.isEmpty {
            Section("Logbook") {
                ForEach(choices, id: \.reference) { Text($0.title).tag($0.reference) }
            }
        }
    }

    private var candidates: [LogbookEntry] {
        guard let session = source.session else { return [] }
        let key = source.circuitKey(for: session)
        return LogbookReferences.sessions(at: key, in: LogbookModel.shared.entries, excluding: source.ownContentHash)
    }
}

/// Matches the two laps by where the car was (#333).
struct LineUpByPositionToggle: View {
    let reference: CoachingSettings.Reference
    @Binding var isOn: Bool

    var body: some View {
        Toggle("Line up by position", isOn: $isOn)
            .help(
                "Match the two laps by where the car was rather than metre for metre: for two laps of one session "
                    + "driven on different lines. A lap from another file is always matched by position."
            )
            .disabled(reference.isAlwaysByPosition)
    }
}

extension CoachingSettings.Reference {
    /// Whether it is another session, which is always matched by position.
    var isAlwaysByPosition: Bool {
        switch self {
        case .otherInput, .logbook: true
        default: false
        }
    }
}
