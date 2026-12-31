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
        source.setSettings(settings, undoName: "Change Coaching Lap", undo: undoManager)
    }

    func setReference(_ reference: CoachingSettings.Reference, selection: CoachingSelection) {
        var settings = selection.settings
        settings.reference = reference
        source.setSettings(settings, undoName: "Change Coaching Reference", undo: undoManager)
    }

    func setAlignByPosition(_ byPosition: Bool, selection: CoachingSelection) {
        var settings = selection.settings
        settings.alignByPosition = byPosition
        source.setSettings(settings, undoName: "Change Coaching Alignment", undo: undoManager)
    }

    /// "Sonoma, 23 Aug 2026, lap 4 · Miata", with the time of day when another of `others` was
    /// driven the same day.
    static func candidateTitle(_ entry: LogbookEntry, among others: [LogbookEntry] = []) -> String {
        [LogbookReferences.phrase(for: entry, lap: nil, among: others), entry.car]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
