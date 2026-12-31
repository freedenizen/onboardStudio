import Foundation
import ProjectModel
import TelemetryKit

/// A session of the Logbook read back with the laps it lists, and what timed them (#934).
extension LogbookReferences {
    /// `loadTimed` with the reading in force for the entry.
    static func loadTimed(
        _ entry: LogbookEntry, through mappings: LogbookMappings, tracks: TrackLibrary?
    ) -> (session: TelemetrySession, timing: SessionTiming)? {
        loadTimed(entry, as: mappings.reading(for: entry), tracks: tracks)
    }

    /// The entry's session as `load` gives it, and what it was timed by: what the entry says, and where it
    /// says nothing, what was found to time its laps as it lists them (`LogbookEntry.note(_:of:)`).
    ///
    /// A file with no laps of its own is read again. Of an entry with nothing noted, by its circuit's lines
    /// (`lapLines(for:in:)`), which are all an earlier build timed one by, then by the start gate the file
    /// recorded: a build that does not know of the note leaves it out of an entry it saves. Of one noted to
    /// have the file's laps, by that gate alone, which comes with the file and needs no `tracks`.
    ///
    /// `numberedChannels` is as for `loadForVideo`.
    static func loadTimed(
        _ entry: LogbookEntry, as reading: SessionReading, tracks: TrackLibrary?, namingTurns: Bool = true,
        numberedChannels: Bool = false
    ) -> (session: TelemetrySession, timing: SessionTiming)? {
        guard let url = entry.resolveFile() else { return nil }
        var settings = entry.readingSettings(reading)
        settings.legacyNumberedChannels = numberedChannels
        if namingTurns, let tracks, let definition = definition(for: entry, in: tracks) {
            settings.turnNames = definition.turnNames
            settings.turnsSetByHand = definition.turnsSetByHand
            settings.cornerLabels = definition.cornerLabels
        }
        guard let session = try? ProjectCompiler.importData(at: url, settings: settings) else { return nil }
        // Every build before split the laps into three equal parts, whatever the circuit's sectors.
        let file = entry.lapTiming ?? .file(sectors: SectorSpec())
        // Read with the line noted, it has no other to be tried by.
        guard !entry.isRuns, file.line == nil, entry.listsLaps(missingFrom: session) else {
            return (session, file)
        }
        let lines = tracks.map { lapLines(for: entry, in: $0) } ?? LapLines()
        let found = entry.timed(by: lines.inOrder + [session.startGate].compactMap(\.self)) { line in
            settings.lapLine = line
            return try? ProjectCompiler.importData(at: url, settings: settings)
        }
        guard let found else { return (session, file) }
        guard lines.inOrder.contains(found.line) else { return (found.session, file) }
        let configuration = found.line == lines.circuit ? nil : entry.configuration
        return (found.session, .circuit(found.line, configuration: configuration, sectors: file.sectors))
    }
}

// MARK: - What a session would be read with (#992)

extension LogbookReferences {
    /// What says which laps each of `entries` has when its file is read now, by its id; without those whose file is not
    /// there. No file is opened, and no drive mounted; but each is looked for, which on a drive in the network can take
    /// long, so not on the main thread.
    ///
    /// The session's own file is all there is to tell: its laps are that one's, and what is measured from them reads no
    /// other. Another logger's file (#936) adds channels to a session, and never a lap or a position
    /// (`TelemetrySession.join(_:fields:)`).
    public static func lapsSources(
        of entries: [LogbookEntry], through mappings: LogbookMappings, tracks: TrackLibrary
    ) -> [UUID: EdgeNote.LapsSource] {
        let (keys, lines) = (mappings.figuresKeys(of: entries), lapLines(for: entries, in: tracks))
        return entries.reduce(into: [:]) { sources, entry in
            guard let lines = lines[entry.id], let file = entry.resolveFile(mounting: false) else { return }
            sources[entry.id] = .init(mappingKey: keys[entry.id] ?? "", lines: lines, file: EdgeNote.FileMark(of: file))
        }
    }
}
