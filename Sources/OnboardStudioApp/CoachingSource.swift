import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// What the Coaching window reads (#396): the session of the video in front, whichever that is, or one session
/// asked for in the Logbook.
enum CoachingSourceKind: Hashable {
    case frontProject
    case logbook(UUID)
}

/// Which of the two the window shows, the pattern `ActiveEditor` set: Session ▸ Coach… asks for the front video's in
/// a video, and for the session selected in the Logbook.
@MainActor @Observable final class CoachingTarget {
    static let shared = CoachingTarget()

    private(set) var kind: CoachingSourceKind = .frontProject
    /// The session being read, kept while the window shows it so its file is read once.
    private(set) var logbookSource: LogbookCoachingSource?
    /// The session of the video in front, kept for the same reason. The window finds it as it is drawn.
    @ObservationIgnored private var followed: LogbookCoachingSource?
    /// Steps each time Coach… or Compare With asks for a reading, so the
    /// Walkthrough starts again at The Lap even when the lap and the reference are the ones it
    /// was left on, a corner page further in (#760).
    private(set) var requests = 0

    /// The source whose steps are in the window's Undo. It outlives the window, whose undo manager may too.
    @ObservationIgnored private var undoOf: String?

    /// Undo takes back what was done to what is on show, not to another session no longer seen: not after the window
    /// turns to another, and not after it is closed and opened on another.
    func keepUndo(_ undo: UndoManager?, of source: String?) {
        guard let undo else { return }
        if source != undoOf { undo.removeAllActions() }
        undoOf = source
    }

    func showFrontProject() {
        requests += 1
        kind = .frontProject
        followed = logbookSource ?? followed
        logbookSource = nil
    }

    /// Both, whose files are read again when their mapping changes.
    var sessionSources: [LogbookCoachingSource] {
        guard let followed, followed !== logbookSource else { return [logbookSource].compactMap(\.self) }
        return [logbookSource, followed].compactMap(\.self)
    }

    /// What the window reads beside `editor`, the video in front (#937): its session, as the Logbook has it; the data
    /// file itself where the Logbook has no session of it.
    func source(beside editor: EditorModel) -> any CoachingSource {
        let own = ProjectCoachingSource(editor: editor)
        guard let entry = own.logbookEntry, editor.coaches(entry) else { return own }
        if let followed, followed.entry.id == entry.id { return followed }
        let source = LogbookCoachingSource(entry: entry)
        followed = source
        return source
    }

    func show(_ entry: LogbookEntry) {
        requests += 1
        if case .logbook(let id) = kind, id == entry.id, let logbookSource {
            logbookSource.entry = entry
            return
        }
        let kept = followed.flatMap { $0.entry.id == entry.id ? $0 : nil }
        kept?.entry = entry
        logbookSource = kept ?? LogbookCoachingSource(entry: entry)
        kind = .logbook(entry.id)
    }
}

/// Where the lap being read comes from, and what the window may do with it: a session in the Logbook, which keeps
/// what is chosen, or a video's data file with no session there, for which the video does (#937). Either has the
/// picture of a video open on it.
@MainActor protocol CoachingSource: AnyObject {
    /// Changes when the thing being read does, so the window reads it again.
    var id: String { get }
    /// The data input the lap comes from; a logbook session stands in with one made from its entry.
    var input: Input? { get }
    var session: TelemetrySession? { get }
    /// Why the session could not be read, when it could not.
    var problem: String? { get }
    var settings: CoachingSettings? { get }
    /// One step of `undo`, the window's own, or of the video that keeps them.
    func setSettings(_ settings: CoachingSettings, undoName: String, undo: UndoManager?)
    /// The laps of the session the driver said do not count (#554): the Logbook entry's when the
    /// session has one, so the Logbook and the project read the same marks.
    var lapMarks: [LapMark] { get }
    /// Leaves `lap` out for `reason`, or counts it again when `reason` is `nil`: one step of Undo.
    func markLap(_ lap: Lap, as reason: LapMark.Reason?, undo: UndoManager?) async
    /// The video that shows the session, for its picture and its playhead; `nil` with none open.
    var editor: EditorModel? { get }
    /// The data file in that video that is the session, where the video has it on its timeline.
    var inputInVideo: Input? { get }
    /// The number lap `number` has in that video, whose laps may be its own; `nil` where it has no such lap.
    func lapInVideo(_ number: Int) -> Int?
    /// The video the choices are kept in, and whose Undo they are steps of; `nil` when the session keeps them.
    var ownVideo: EditorModel? { get }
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
    /// picture; nothing when no clip shows the corner (#516), with why when one covers it (#1016).
    func watchClips(
        for comparison: CornerComparison, analysis: CoachingAnalysis, selection: CoachingSelection
    ) async -> WatchFootage
    /// The video files that show `input`'s session, each recording's first then its chapters (#573).
    func trafficVideoFiles(for input: Input) -> [URL]
    /// What they showed ahead, in the session's time; `nil` until they have been read for traffic.
    func pictureSamples(for input: Input, session: TelemetrySession) -> [PictureSample]?
}

extension CoachingSource {
    /// The video open on the session when it has no clip: it has no corner to show, and a clip can be added to it (#1080).
    var videoWithoutClip: EditorModel? { editor.flatMap { $0.project.videoInputs.isEmpty ? $0 : nil } }

    /// Whether there is a clip to look at: the video's, or the day's of a Logbook session.
    var hasClip: Bool {
        if let editor, !editor.project.videoInputs.isEmpty { return true }
        return (self as? LogbookCoachingSource).map { !LogbookModel.shared.clips(of: $0.entry).isEmpty } ?? false
    }
}

/// A video's data file, whose choices the video keeps: what the window reads when the Logbook has no session of it,
/// and what the video itself is compared by.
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
    var inputInVideo: Input? { input }
    var ownVideo: EditorModel? { model }
    func lapInVideo(_ number: Int) -> Int? { number }

    func setSettings(_ settings: CoachingSettings, undoName: String, undo: UndoManager?) {
        var settings = settings
        // The window's choices do not carry the laps left out; keep them for the input (#554).
        settings.lapMarks = model.project.coaching?.lapMarks(for: settings.dataInputID) ?? []
        model.edit(undoName) { $0.coaching = settings }
    }

    /// The Logbook entry the input was entered as, while it is still in the Logbook; `nil` for one relinked to another
    /// file than that session's, whose laps those are not.
    var logbookEntry: LogbookEntry? {
        guard let settings = input?.dataSettings, !settings.mappingDetached else { return nil }
        return settings.logbookEntryID.flatMap { LogbookModel.shared.entry(id: $0) }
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
/// file, and each is a step of the Coaching window's own Undo (#937).
@MainActor @Observable final class LogbookCoachingSource: CoachingSource {
    /// As the Logbook has it now, so that what Undo puts back, or the Logbook's window changes, is read here too.
    var entry: LogbookEntry {
        get {
            let logbook = LogbookModel.shared
            return logbook.hasLoaded ? logbook.entry(id: given.id) ?? given : given
        }
        set { given = newValue }
    }
    /// As it was given or last changed here, for before the Logbook has been read.
    private var given: LogbookEntry
    /// What the file was read with (#931), once it has been.
    private var reading = SessionReading.asInTheFile
    /// The file as read, without the marks.
    private var loaded: TelemetrySession?
    /// The session with the traffic marks kept on the entry (#571).
    var session: TelemetrySession? {
        guard var session = loaded ?? sessionInVideo else { return nil }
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
        given = entry
    }

    var id: String { "logbook-\(given.id.uuidString)" }

    /// The video open on the session: the one in front, if that is one.
    var editor: EditorModel? {
        let videos = ActiveEditor.shared
        if let open = videos.editor(coaching: entry) { return open }
        // The one the window follows, whose own window may not have told of itself yet.
        guard case .frontProject = CoachingTarget.shared.kind, let front = videos.editor, front.coaches(entry) else {
            return nil
        }
        return front
    }

    var inputInVideo: Input? { editor.flatMap { ProjectCoachingSource(editor: $0).input } }
    var ownVideo: EditorModel? { nil }

    /// The video's reading of the file, where the Logbook cannot find it and the video can: it has the session's laps.
    private var sessionInVideo: TelemetrySession? {
        guard problem != nil, let input = inputInVideo, input.dataSettings?.followsLogbookLaps == true else {
            return nil
        }
        return editor?.sessions[input.id]
    }

    /// By when it was driven, which is the same in both: a video can have laps of its own.
    func lapInVideo(_ number: Int) -> Int? {
        guard let lap = session?.laps.first(where: { $0.number == number }), let input = inputInVideo else {
            return nil
        }
        return Self.lap(as: lap, in: editor?.sessions[input.id]?.laps ?? [])?.number
    }

    /// The one of `laps` driven when `lap` was. A crossing can fall a little elsewhere in a file worked on another way.
    static func lap(as lap: Lap, in laps: [Lap]) -> Lap? {
        laps.first {
            guard abs($0.start - lap.start) < 0.25 else { return false }
            guard let end = $0.end, let other = lap.end else { return $0.end == nil && lap.end == nil }
            return abs(end - other) < 0.25
        }
    }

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

    func setSettings(_ settings: CoachingSettings, undoName: String, undo: UndoManager?) {
        let logbook = LogbookModel.shared
        logbook.saveCoaching(settings, of: entry, name: undoName, undo: undo)
        if let changed = logbook.entry(id: entry.id) { entry = changed }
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
