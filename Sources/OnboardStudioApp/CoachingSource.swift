import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// What the Coaching window reads (#396): the front project's lap, as it always has, or one
/// logbook session with no project open at all.
enum CoachingSourceKind: Hashable {
    case frontProject
    case logbook(UUID)
}

/// Which of the two the window shows, the pattern `ActiveEditor` set: Video ▸ Coaching… asks
/// for the front project, the Logbook's Coach… for a session.
@MainActor @Observable final class CoachingTarget {
    static let shared = CoachingTarget()

    private(set) var kind: CoachingSourceKind = .frontProject
    /// The session being read, kept while the window shows it so its file is read once.
    private(set) var logbookSource: LogbookCoachingSource?
    /// Steps each time Coach…, Compare With or Video ▸ Coaching… asks for a reading, so the
    /// Walkthrough starts again at The Lap even when the lap and the reference are the ones it
    /// was left on, a corner page further in (#760).
    private(set) var requests = 0

    func showFrontProject() {
        requests += 1
        kind = .frontProject
        logbookSource = nil
    }

    func show(_ entry: LogbookEntry) {
        requests += 1
        if case .logbook(let id) = kind, id == entry.id, let logbookSource {
            logbookSource.entry = entry
            return
        }
        logbookSource = LogbookCoachingSource(entry: entry)
        kind = .logbook(entry.id)
    }
}

/// Where the lap being read comes from, and what the window may do with it. A project can seek
/// and film; a logbook session is the numbers alone, and offers to make a project instead. Both plan.
@MainActor protocol CoachingSource: AnyObject {
    /// Changes when the thing being read does, so the window reads it again.
    var id: String { get }
    /// The data input the lap comes from; a logbook session stands in with one made from its entry.
    var input: Input? { get }
    var session: TelemetrySession? { get }
    /// Why the session could not be read, when it could not.
    var problem: String? { get }
    var settings: CoachingSettings? { get }
    func setSettings(_ settings: CoachingSettings, undoName: String)
    /// The laps of the session the driver said do not count (#554): the Logbook entry's when the
    /// session has one, so the Logbook and the project read the same marks.
    var lapMarks: [LapMark] { get }
    /// Leaves `lap` out for `reason`, or counts it again when `reason` is `nil`: one step of Undo.
    func markLap(_ lap: Lap, as reason: LapMark.Reason?, undo: UndoManager?) async
    /// The project behind the reading; `nil` for a logbook session, which has no playhead and no
    /// picture.
    var editor: EditorModel? { get }
    /// The logbook's key for the circuit the session is at, for the references offered.
    func circuitKey(for session: TelemetrySession) -> String
    /// The session's own bytes, so it is not offered as its own reference.
    var ownContentHash: String? { get }
    /// What the coaching sheet is headed with.
    var details: ProjectDetails { get }
    /// What the last export said, shown by a window with no status line of its own.
    var message: String? { get set }
    func load() async
    func exportSheet(_ sheet: CoachingSheet, as format: CoachingSheetFormat)
    /// What the circuit's plan is kept under; `nil` when the circuit is not one the app knows (#458).
    var planKey: String? { get }
    /// Where the circuit is chosen when there is none.
    var circuitChoice: PlanCircuitChoice { get }
    /// What Watch plays for `comparison`: this lap's corner, then the reference's when it has a
    /// picture; empty when nothing shows the corner (#516).
    func watchClips(
        for comparison: CornerComparison, analysis: CoachingAnalysis, selection: CoachingSelection
    ) async -> [WatchClip]
    /// The video files that show `input`'s session, each recording's first then its chapters (#573).
    func trafficVideoFiles(for input: Input) -> [URL]
    /// What they showed ahead, in the session's time; `nil` until they have been read for traffic.
    func pictureSamples(for input: Input, session: TelemetrySession) -> [PictureSample]?
}

/// The front project, as the window has always read it.
@MainActor final class ProjectCoachingSource: CoachingSource {
    let editor: EditorModel?
    private let model: EditorModel
    /// The data file it is of, where that is not the one Coaching reads.
    private let file: InputID?

    init(editor: EditorModel, of file: InputID? = nil) {
        self.editor = editor
        self.file = file
        model = editor
    }

    var id: String { "project-\(ObjectIdentifier(model).hashValue)" }

    /// The input the settings name, else the one the laps come from.
    var input: Input? {
        if let file { return model.project.input(file) }
        if let id = model.project.coaching?.dataInputID,
            let input = model.project.dataInputs.first(where: { $0.id == id })
        {
            return input
        }
        return model.lapInput
    }

    var session: TelemetrySession? { input.flatMap { model.sessions[$0.id] } }
    var problem: String? { input.flatMap { model.problems[$0.id] } }
    var settings: CoachingSettings? { model.project.coaching }

    func setSettings(_ settings: CoachingSettings, undoName: String) {
        var settings = settings
        // The window's choices do not carry the laps left out; keep them for the input (#554).
        settings.lapMarks = model.project.coaching?.lapMarks(for: settings.dataInputID) ?? []
        model.edit(undoName) { $0.coaching = settings }
    }

    /// The Logbook entry the input was entered as, while it is still in the Logbook.
    var logbookEntry: LogbookEntry? {
        input?.dataSettings?.logbookEntryID.flatMap { LogbookModel.shared.entry(id: $0) }
    }

    var lapMarks: [LapMark] {
        if let entry = logbookEntry { return entry.lapMarks }
        guard let input else { return [] }
        return model.project.coaching?.lapMarks(for: input.id) ?? []
    }

    func markLap(_ lap: Lap, as reason: LapMark.Reason?, undo: UndoManager?) async {
        let name = reason == nil ? "Count \(lap.title)" : "Leave \(lap.title) Out"
        // A session in the Logbook keeps its marks there, where its figures are read with them.
        if let entry = logbookEntry {
            await LogbookModel.shared.markLap(lap.number, of: entry.id, as: reason, undo: undo)
            return
        }
        guard let input else { return }
        var settings = model.project.coaching ?? CoachingSettings(dataInputID: input.id)
        guard settings.dataInputID == input.id, settings.lapMarks.mark(of: lap)?.reason != reason else { return }
        settings.lapMarks = settings.lapMarks.marking(lap, as: reason)
        model.edit(name) { $0.coaching = settings }
    }

    func circuitKey(for session: TelemetrySession) -> String {
        guard let input else { return "" }
        return LogbookReferences.circuitKey(for: input, session: session, entries: LogbookModel.shared.entries)
    }

    var ownContentHash: String? {
        input?.dataSettings?.logbookEntryID.flatMap { id in
            LogbookModel.shared.entries.first { $0.id == id }?.file.contentHash
        }
    }

    var details: ProjectDetails { model.project.details }

    var message: String? {
        get { model.statusMessage }
        set { model.statusMessage = newValue }
    }

    func load() async {}

    func exportSheet(_ sheet: CoachingSheet, as format: CoachingSheetFormat) {
        model.exportCoachingSheet(sheet, as: format)
    }
}

/// One logbook session, read in on demand (#396): its choices are kept on the entry, a library
/// file, so they are not undoable — the Logbook's Undo is its own window's (#454), and the
/// Coaching window has none of its own for a session.
@MainActor @Observable final class LogbookCoachingSource: CoachingSource {
    var entry: LogbookEntry
    /// What the file was read with (#931), once it has been.
    private var reading = SessionReading.asInTheFile
    /// The file as read, without the marks.
    private var loaded: TelemetrySession?
    /// The session with the traffic marks kept on the entry (#571).
    var session: TelemetrySession? {
        guard var session = loaded else { return nil }
        session.traffic = entry.coaching?.traffic(for: InputID(entry.id)) ?? []
        return session
    }

    var lapMarks: [LapMark] { entry.lapMarks }

    func markLap(_ lap: Lap, as reason: LapMark.Reason?, undo: UndoManager?) async {
        let logbook = LogbookModel.shared
        await logbook.markLap(lap.number, of: entry.id, as: reason, undo: undo)
        if let changed = logbook.entry(id: entry.id) { entry = changed }
    }
    private(set) var problem: String?
    var message: String?

    init(entry: LogbookEntry) {
        self.entry = entry
    }

    var id: String { "logbook-\(entry.id.uuidString)" }
    let editor: EditorModel? = nil

    /// A stand-in for the input a project would have: its id is the entry's, so settings saved
    /// on the entry name it.
    var input: Input? {
        // Read as the logbook reads it, in runs when it is timed in runs (#552).
        var settings = entry.readingSettings(reading)
        settings.logbookEntryID = entry.id
        return Input(
            id: InputID(entry.id), label: entry.title, source: MediaReference(path: entry.file.path),
            kind: .data(settings))
    }

    var settings: CoachingSettings? { entry.coaching }

    func setSettings(_ settings: CoachingSettings, undoName: String) {
        // On the entry as it is: this one may be from before its laps were timed another way (#934).
        var changed = LogbookModel.shared.entry(id: entry.id) ?? entry
        changed.coaching = settings
        entry = changed
        LogbookModel.shared.save(changed)
    }

    func circuitKey(for session: TelemetrySession) -> String { LogbookFilter.circuitKey(of: entry) }
    var ownContentHash: String? { entry.file.contentHash }

    /// The session as the sheet heads it: where, when, who, in what.
    var details: ProjectDetails {
        var details = ProjectDetails()
        details.track = entry.title
        details.date = entry.date.map { $0.formatted(date: .long, time: .omitted) } ?? ""
        details.driver = entry.driver
        details.car = entry.car
        return details
    }

    func load() async {
        guard loaded == nil else { return }
        await read()
    }

    /// Whether the session, or the one it is coached against, is one of `sessions`.
    func readsAny(of sessions: Set<UUID>) -> Bool {
        if case .logbook(let other, _) = entry.coaching?.reference, sessions.contains(other) { return true }
        return sessions.contains(entry.id)
    }

    /// The mapping in force for the session changed (#931): its file is read again, what was read staying
    /// on screen until it has been. A first reading still under way is of the mapping now in force when it
    /// lands (`LogbookModel.session(for:)`).
    func mappingChanged() {
        guard loaded != nil || problem != nil else { return }
        Task { await read() }
    }

    private func read() async {
        let logbook = LogbookModel.shared
        let read = await logbook.sessionWithLaps(for: entry)
        if let changed = logbook.entry(id: entry.id) { entry = changed }
        problem = read.problem?.words
        if let session = read.session {
            loaded = session
            reading = logbook.mappings.reading(for: entry)
            // A clip given to the session by hand and not lined up yet is, from now (#751).
            ClipLineUps.shared.lineUpIfNeeded(entry, session: session)
        } else if read.problem != nil, read.problem != .fileNotRead {
            loaded = nil
        }
    }

    func exportSheet(_ sheet: CoachingSheet, as format: CoachingSheetFormat) {
        switch CoachingSheetExporter.export(sheet, as: format) {
        case .success(let url): message = "Exported the coaching sheet as \(url.lastPathComponent)."
        case .failure(let error): message = "Could not write the coaching sheet: \(error.localizedDescription)"
        case nil: break
        }
    }
}
