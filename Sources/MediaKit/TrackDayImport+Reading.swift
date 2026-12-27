import AVFoundation
import Foundation
import Importers
import ProjectModel
import TelemetryKit

/// Reading one file of a track day, apart from filing it: what the file is, whether the logbook
/// has it, and the session or the recording as the file alone describes it.
extension TrackDayImport {
    /// What reading one file came to, before anything is filed for it: an answer already — in the
    /// logbook, not a file this app reads — or what was read.
    enum Read<Value: Sendable>: Sendable {
        case done(Filed)
        case read(Value)
    }

    /// A camera recording (#394): probed for its clock and length, then filed on its day — or kept
    /// back, when a day was chosen and the clip's clock says another (#456).
    static func importClip(_ first: URL, chapters: [URL], into logbook: Logbook, batch: Batch) async -> Filed {
        switch await probe(first, chapters: chapters, in: logbook) {
        case .done(let filed): return filed
        case .read(let clip):
            if batch.strays == .kept, let day = batch.day, let stray = Stray(clip, at: first, against: day) {
                return Filed(outcome: .waiting(stray))
            }
            return fileClipOrSayWhy(clip, first: first, into: logbook, batch: batch)
        }
    }

    /// The recording as probed, unless it is one the logbook has or a video this app made.
    static func probe(_ first: URL, chapters: [URL], in logbook: Logbook) async -> Read<ClipRecord> {
        // A video exported from a session's project, picked up with the day's folder or offered by
        // the panel beside the footage, is the finished overlay, not that session's picture (#468).
        let path = first.standardizedFileURL.path
        if let source = logbook.entries().first(where: { entry in
            entry.exports.contains { URL(fileURLWithPath: $0.path).standardizedFileURL.path == path }
        }) {
            return .done(Filed(outcome: .ownExport(source)))
        }
        do {
            // Known by its first mebibyte, before anything is probed (#820): a day's folder added
            // again read every recording's clock from its telemetry first, to find it was there.
            if let (hex, _) = try? ClipMatcher.fingerprint(of: first),
                let existing = knownClip(fingerprint: hex, in: logbook)
            {
                return .done(Filed(outcome: .clipAlreadyThere(existing)))
            }
            let clip = try await ClipMatcher.record(first, chapters: chapters)
            if let existing = knownClip(clip, in: logbook) { return .done(Filed(outcome: .clipAlreadyThere(existing))) }
            return .read(clip)
        } catch {
            return .done(Filed(outcome: .failed(unreadableClip(first, error))))
        }
    }

    static func fileClipOrSayWhy(_ clip: ClipRecord, first: URL, into logbook: Logbook, batch: Batch) -> Filed {
        do {
            return try fileClip(clip, first: first, into: logbook, batch: batch)
        } catch {
            return Filed(outcome: .failed(unreadableClip(first, error)))
        }
    }

    /// Why a recording could not be read, about the file and what to do with it. The system's
    /// own words for an empty file are "Cannot Open", which says neither (#665).
    static func unreadableClip(_ url: URL, _ error: Error) -> String {
        if (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == 0 {
            return "the file is empty; copy it from the camera's card again"
        }
        if (error as NSError).domain == AVFoundationErrorDomain {
            return "macOS cannot open it as a video file. It may be incomplete; copy it from the camera's card again"
        }
        return reason(error)
    }

    /// Why a file could not be read, for its line after "could not be read: ": the error's own
    /// account in the driver's words (#757) — never "The operation couldn't be completed.
    /// (Importers.ImportError error 0.)" — begun in lower case and without a closing full stop.
    static func reason(_ error: Error) -> String {
        var text = Diagnostics.message(for: error).trimmingCharacters(in: .whitespaces)
        if text.hasSuffix(".") { text.removeLast() }
        // "It is damaged…" reads on after the colon; "GX010001.MP4 is…" and "macOS…" keep theirs.
        if let first = text.first, first.isUppercase, text.dropFirst().first?.isLowercase == true,
            text.hasPrefix("It ") || text.hasPrefix("The ") || text.hasPrefix("Nothing ")
        {
            text = first.lowercased() + text.dropFirst()
        }
        return text
    }

    /// One telemetry file: read, then filed on its day — or kept back, when a day was chosen and
    /// the file says it is from another (#456).
    static func importOne(_ url: URL, into logbook: Logbook, batch: Batch) -> Filed {
        switch read(url, in: logbook, batch: batch) {
        case .done(let filed): return filed
        case .read(let reading):
            if batch.strays == .kept, let day = batch.day, let stray = Stray(reading, at: url, against: day) {
                // A drive the logbook has from another file is that, not a file to ask about (#465).
                if let twin = logbook.entry(sameSessionAs: reading.entry) { return Filed(outcome: .sameSession(twin)) }
                return Filed(outcome: .waiting(stray))
            }
            return file(reading, into: logbook, batch: batch)
        }
    }

    /// How a file is read as it is added: timed by `line`, split into `sectors`, and with the turns of `definition`.
    private static func options(
        line: LapLineSpec?, sectors: SectorSpec? = nil, definition: TrackDefinition? = nil
    ) -> SessionBuilder.Options {
        var options = SessionBuilder.Options()
        options.finishLine = line.map(ProjectCompiler.finishLine)
        options.ignoreFirstCrossings = line?.ignoreFirstCrossings ?? 0
        if let sectors { options.sectorMode = ProjectCompiler.sectorMode(sectors) }
        guard let definition else { return options }
        options.turnNames = definition.turnNames
        options.turnsSetByHand = definition.turnsSetByHand
        options.cornerLabels = definition.cornerLabels
        return options
    }

    /// The session as its file alone describes it, unless the logbook has the file or it is not
    /// one this app reads.
    static func read(_ url: URL, in logbook: Logbook, batch: Batch) -> Read<Reading> {
        do {
            let hashed = try LogbookEntry.hash(of: url)
            if let existing = logbook.entry(forContentHash: hashed.hex) {
                return .done(Filed(outcome: .alreadyThere(existing)))
            }
            guard let candidate = try FormatDetector.detect(url) else { return .done(Filed(outcome: .notRecognised)) }
            var session = try candidate.importer.importSession(at: url, options: SessionBuilder.Options())
            guard session[.latitude] != nil || !session.laps.isEmpty || !session.channels.isEmpty else {
                return .done(Filed(outcome: .noData))
            }
            let match = CircuitCatalog.identify(session)
            // A file that recorded a start and a finish gate is a point-to-point course: read it
            // again in runs between them (#552), as adding it to a project does.
            let lines = RunLines(session.lapGeometry)
            if let lines {
                var settings = DataInputSettings(lapLine: lines.start, runFinishLine: lines.finish)
                settings.importerID = candidate.id
                if let again = try? ProjectCompiler.importData(at: url, settings: settings) { session = again }
            }
            // Which of the circuit's configurations it drove, from where its turns are (#549), and
            // the names that configuration keeps for them, so its corners are read by their names.
            // A course timed in runs is a layout of its own, not one of a circuit's configurations.
            let kept = lines == nil ? match.map { batch.tracks?.configurations(of: $0.circuit.id) ?? [] } ?? [] : []
            var timed: FileTiming?
            if lines == nil {
                // A clip or a phone log with no laps of its own is timed by its start gate or its circuit's
                // line, as adding it to a video would.
                var timing = FileTiming(of: session, among: kept) { line in
                    try? candidate.importer.importSession(at: url, options: options(line: line))
                }
                let definition = kept.first { $0.configuration == timing.configuration }
                timing.take(definition) { line, sectors in
                    let options = options(line: line, sectors: sectors, definition: definition)
                    return try? candidate.importer.importSession(at: url, options: options)
                }
                (session, timed) = (timing.session, timing)
            }
            // As the file alone describes it; the day's circuit, car and driver come with the filing.
            var entry = try LogbookEntry.make(
                session: session, file: url, importerID: candidate.id, circuitID: match?.circuit.id, hashed: hashed)
            entry.configuration = timed?.configuration
            entry.lapTiming = timed?.timing
            // Its circuit's line was just tried, and gave it nothing: it is not offered to be timed by it (#934).
            if entry.isUntimed, session.hasPosition {
                entry.circuitLineTried = entry.circuitLine { key in kept.first { $0.id == key }?.startFinish }?.line
            }
            if lines != nil { entry.readRuns(lines, of: session, among: logbook.entries()) }
            return .read(Reading(entry: entry, fileDriver: session.info.driverName))
        } catch {
            return .done(Filed(outcome: .failed(reason(error))))
        }
    }
}
