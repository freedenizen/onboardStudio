import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

// Kept out of `CoachingContent`'s body, which SwiftLint holds to 250 lines.
extension CoachingContent {
    /// Reads what the window needs. A video opened on its own has not read the Logbook, whose sessions are offered
    /// here.
    func load() async {
        LogbookModel.shared.loadIfNeeded()
        await source.load()
    }

    // MARK: - Choosing

    func setLap(_ number: Int, selection: CoachingSelection) {
        var settings = selection.settings
        settings.lap = number
        source.setSettings(settings, undoName: "Change Coaching Lap")
    }

    func setReference(_ reference: CoachingSettings.Reference, selection: CoachingSelection) {
        var settings = selection.settings
        settings.reference = reference
        source.setSettings(settings, undoName: "Change Coaching Reference")
    }

    func setAlignByPosition(_ byPosition: Bool, selection: CoachingSelection) {
        var settings = selection.settings
        settings.alignByPosition = byPosition
        source.setSettings(settings, undoName: "Change Coaching Alignment")
    }

    /// Whether the video coached has its laps from the Logbook, whose numbers then stand for the same laps in it (#934).
    private func followsLaps(_ selection: CoachingSelection) -> Bool {
        source.editor?.project.input(selection.settings.dataInputID)?.dataSettings?.followsLogbookLaps == true
    }

    /// The logbook's sessions at this circuit (#352): the personal best and the last visit first,
    /// then every one by date and car, and the one chosen whatever it is. Nothing when there is none.
    @ViewBuilder
    func logbookChoices(selection: CoachingSelection) -> some View {
        // Read as the window opens (`load`), which may be after this is first asked for.
        let entries = LogbookModel.shared.hasLoaded ? LogbookModel.shared.entries : nil
        // The session being coached, when the logbook has it: what the others are to it (#661).
        let own = source.ownContentHash.flatMap { hash in entries?.first { $0.file.contentHash == hash } }
        let choices = LogbookReferences.choices(
            among: logbookCandidates(for: selection), for: own, stored: selection.reference, entries: entries,
            inVideo: source.editor != nil && !followsLaps(selection))
        if !choices.isEmpty {
            Section("Logbook") {
                ForEach(choices, id: \.reference) { Text($0.title).tag($0.reference) }
            }
        }
    }

    /// "Sonoma, 23 Aug 2026, lap 4 · Miata", with the time of day when another of `others` was
    /// driven the same day.
    static func candidateTitle(_ entry: LogbookEntry, among others: [LogbookEntry] = []) -> String {
        [LogbookReferences.phrase(for: entry, lap: nil, among: others), entry.car]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Whether the reference is another session, which is always matched by position.
    static func isAlwaysByPosition(_ reference: CoachingSettings.Reference) -> Bool {
        switch reference {
        case .otherInput, .logbook: true
        default: false
        }
    }

    func logbookCandidates(for selection: CoachingSelection) -> [LogbookEntry] {
        guard let session = source.session else { return [] }
        let key = source.circuitKey(for: session)
        return LogbookReferences.sessions(at: key, in: LogbookModel.shared.entries, excluding: source.ownContentHash)
    }
}
