import Foundation
import ProjectModel
import TelemetryKit

/// A session's kept figures and the attribute mapping in force for it (#931): read again from its file
/// when they were read with another.
extension LogbookReferences {
    /// The entry's session for its figures to be read from: through `mapping`, and with the laps the
    /// entry lists. A file with no laps of its own was timed by its circuit's line when it was added;
    /// read without that line it has none, so it is read with the line in `tracks` when that is still
    /// the one that times them.
    static func sessionForFigures(
        of entry: LogbookEntry, mapping: AttributeMappingTable, tracks: TrackLibrary?
    ) -> TelemetrySession? {
        guard let session = load(entry, mapping: mapping, tracks: tracks) else { return nil }
        guard !entry.laps.isEmpty, session.laps.isEmpty, !entry.isRuns, let tracks, let url = entry.resolveFile(),
            let definition = definition(for: entry, in: tracks), let line = definition.startFinish
        else { return session }
        var settings = entry.readingSettings(mapping: mapping)
        settings.lapLine = line
        settings.turnNames = definition.turnNames
        settings.turnsSetByHand = definition.turnsSetByHand
        settings.cornerLabels = definition.cornerLabels
        guard let timed = try? ProjectCompiler.importData(at: url, settings: settings), entry.timesLapsAlike(timed)
        else { return session }
        return timed
    }

    /// Reads the entry's figures again from its file when they were read with another mapping than the
    /// one in force for it, on the entry alone: nothing is saved. Slow when there is something to read;
    /// call it off the main thread. An entry whose file cannot be read keeps its figures, and says so
    /// (`LogbookEntry.unreadMappingKey`) when the file was there.
    @discardableResult
    public static func readFigures(
        of entry: inout LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary? = nil
    ) -> MappingReadingQueue.Outcome {
        let mapping = mappings.inForce(for: entry)
        let key = mapping.readingKey
        guard entry.needsReading(withMapping: key) else { return .nothingToDo }
        guard let file = entry.resolveFile(), FileManager.default.fileExists(atPath: file.path) else { return .missing }
        guard let session = sessionForFigures(of: entry, mapping: mapping, tracks: tracks) else {
            entry.unreadMappingKey = key
            return .unreadable
        }
        entry.readFiguresForMapping(of: session)
        return .read
    }

    /// Writes what `readFigures(of:through:tracks:)` made of a copy of a session on the session as it
    /// is now, and returns it as saved. `nil`, and nothing written, when it is gone from the Logbook or
    /// was changed meanwhile in what the figures are read with: its mapping, or the laps left out.
    ///
    /// Its date of change stays: nobody edited it, and an exported copy that somebody did edit is not
    /// to lose to it.
    @discardableResult
    public static func keepFigures(of read: LogbookEntry, in logbook: Logbook, through mappings: LogbookMappings) throws
        -> LogbookEntry?
    {
        guard let latest = logbook.entry(id: read.id), latest.lapMarks == read.lapMarks,
            latest.runLines == read.runLines, latest.measuresPerformance == read.measuresPerformance,
            mappings.inForce(for: latest).readingKey == mappings.inForce(for: read).readingKey
        else { return nil }
        let entry = latest.takingFigures(from: read)
        try logbook.save(entry, keepingModified: true)
        return entry
    }
}
