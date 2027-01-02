import AVFoundation
import AppKit
import Combine
import Foundation
import MediaKit
import Observation
import ProjectModel
import RenderKit
import SwiftUI
import TelemetryKit

/// Per-window editor state: selection, playback, the compiled preview, and the edit entry points
/// the views call. Owns a `PreviewController` that keeps an `AVPlayer` in sync with the project.
@Observable
final class EditorModel {
    let document: ProjectDocument
    var fileURL: URL?
    var undoManager: UndoManager?
    /// The window this project is edited in, for the name its document has (`DocumentNamer`).
    @ObservationIgnored weak var window: NSWindow?
    /// Which open project objects on the pasteboard were copied from, while it is open (#893): a
    /// paste back into it keeps their data and segments, and anywhere else binds them afresh.
    @ObservationIgnored let pasteboardSource = UUID()

    /// The object the inspector shows. Setting it — even to the object already there — means
    /// "just this one" and drops the rest of a multiple selection; `selectObject(_:extending:)`
    /// builds one. (Only on a change, a right-click Delete on the primary row deleted the whole
    /// selection.)
    var selectedObjectID: DisplayObjectID? {
        didSet { additionalSelection = [] }
    }
    /// The rest of a multiple selection, or of the selected object's group (#90).
    var additionalSelection: Set<DisplayObjectID> = []
    var selectedInputID: InputID?
    var selectedSegmentID: SegmentID?
    var selectedMarkerID: MarkerID?
    var showSyncWizard = false
    /// View ▸ Hide Inspector (⌥⌘I) (#280). Remembered between launches, as the sidebar is.
    /// Read with `bool(forKey:)`: a launch argument (the UI tests pass one) arrives as a string.
    var showInspector =
        UserDefaults.standard.object(forKey: "showInspector") == nil
        ? true : UserDefaults.standard.bool(forKey: "showInspector")
    {
        didSet { UserDefaults.standard.set(showInspector, forKey: "showInspector") }
    }
    var showExport = false
    /// The range last chosen in the export sheet, which it opens on next time (#759): in memory,
    /// for as long as the window is open, and never in the project file.
    @ObservationIgnored var exportRangeChoice: ExportRangeChoice?
    /// Framing or cropping the picture on the preview (#275, #276); `nil` when neither is on.
    /// See EditorModel+Framing.swift.
    var pictureTool: PictureTool? { didSet { if pictureTool != oldValue { scheduleCompile() } } }
    /// What the open tool had when it was opened, which Cancel restores and Done's undo returns to.
    var pictureToolEntry: PictureToolEntry?
    /// A lap or range to export as a video for a phone; the sheet is open while this is set (#151).
    var clipRequest: ClipRequest?
    /// Files and folders being entered in the logbook; the sheet is open while this is set (#346).
    var trackDayRequest: TrackDayRequest?
    /// Data files waiting for the user to say whose they are; the sheet is open while this is set
    /// (#841).
    var whoseFileRequest: WhoseFileRequest?
    /// Video ▸ Export Coaching Debrief… is open (#327).
    var showDebrief = false
    var showSaveTemplate = false
    /// Video ▸ Compare Laps… is open (#154).
    var showCompareLaps = false
    /// A scratch range marked with I and O (#230): shown on the ruler and offered by the export
    /// sheet. Not saved with the project, as a selection is not.
    var markIn: Double?
    var markOut: Double?
    /// The file to offer for upload, set when an export finishes or a file is chosen from the menu.
    var uploadURL: URL?
    var motionSyncTask: Task<Void, Never>?
    var motionSyncProgress: Double?
    /// Timeline magnification: 1 fits the whole project, larger values scroll.
    var timelineZoom: Double = 1
    /// Where the zoomed timeline is scrolled to, as a fraction of the whole (0 = start).
    var timelineScrollFraction: Double = 0
    /// Whether drags snap to clip edges and the playhead (the magnet).
    var snappingEnabled = true
    /// The first-run tour's current step, `nil` when it is not showing.
    var tourStep: Int?
    var errorMessage: String? {
        didSet { if let errorMessage { activity.record(errorMessage, isProblem: true) } }
    }
    /// What the app last did on the user's behalf, shown in the status line. Every message is also
    /// kept in `activity`, so one replacing another loses nothing (#112).
    var statusMessage: String? {
        didSet { if let statusMessage, statusMessage != oldValue { activity.record(statusMessage) } }
    }
    /// Everything the status line and the error alerts have said since the project opened.
    var activity = ActivityLog()
    /// The activity popover is open.
    var showActivity = false

    let preview = PreviewController()
    private(set) var loaded: ProjectCompiler.LoadedProject?
    /// Most recent import result, including ones superseded before they were applied, so the next
    /// compile can reuse whatever sessions and media info are still valid.
    var reusableLoad: ProjectCompiler.LoadedProject?
    /// While a compile is in flight, the names of the data files it reads for the first time
    /// (`dataFilesBeingRead`); `nil` with none in flight.
    private(set) var compileReads: [String]?
    /// The last compile ended in an error; `false` again once the next begins.
    private(set) var compileFailed = false
    private var compilePending = false
    private var lastCompiledProject: Project?
    private var documentSubscription: AnyCancellable?

    /// Observed mirror of `document.project`. The document is an `ObservableObject`, which
    /// `@Observable` views do not track, so every document change (edits, undo, redo, revert)
    /// is copied here and triggers a recompile.
    private(set) var project: Project

    /// Takes no part in the document until `followDocument()`: SwiftUI makes an editor each time it makes the window's
    /// view again, and keeps the first.
    init(document: ProjectDocument, fileURL: URL?) {
        self.document = document
        self.fileURL = fileURL
        project = document.project
        preview.onTimeChange = { [weak self] _ in self?.playheadDidMove() }
        followPlayhead()
    }

    func syncFromDocument() {
        guard document.project != project else { return }
        project = document.project
        lookAtWhoseLaps()
        // An undo can take away an object that is still selected; a selection naming objects
        // that no longer exist would group or delete nothing, or a group of one (#90).
        if let id = selectedObjectID, project.displayObject(id) == nil { selectedObjectID = nil }
        additionalSelection = additionalSelection.filter { project.displayObject($0) != nil }
        followPlayhead()
        scheduleCompile()
    }

    /// The start of the segment in effect at the playhead (`-infinity` before the first). Objects
    /// and the editing segment are resolved here rather than at `currentTime`: they are the same,
    /// but this changes only at segment boundaries, so the sidebar, the inspector and the preview's
    /// handles stop redrawing on every tick of playback — they were keeping the main thread busy
    /// (#279).
    /// Written only by `followPlayhead()` (EditorModel+Playhead.swift).
    var playheadResolutionTime = -Double.infinity

    var location: ProjectLocation {
        ProjectLocation(fileURL ?? URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "Untitled.onboardproj"))
    }
    var selectedObject: DisplayObject? { selectedObjectID.flatMap(project.displayObject) }
    var selectedSegment: Segment? { selectedSegmentID.flatMap(project.timeline.segment) }
    var selectedInput: Input? { selectedInputID.flatMap(project.input) }
    var isPlaying: Bool { preview.isPlaying }
    var currentTime: Double { preview.currentTime }
    var duration: Double { preview.duration }
    var sessions: [InputID: TelemetrySession] { loaded?.sessions ?? [:] }
    /// Inputs whose files could not be loaded, with the reason.
    var problems: [InputID: String] { loaded?.problems ?? [:] }

    // MARK: - Editing (`edit` itself is in EditorModel+Styles.swift, with what it does for speed scales)

    /// Videos just added, to be cropped to fill the frame once their size is known (#705), in the
    /// order they were added; and what the status line said of adding them, which that adds to.
    var pendingFill: [InputID] = []
    var videoAddNote: String?
    /// What the status line says of the last step the app took for the user, which an Undo of
    /// that step takes away and its Redo brings back (#894). Bookkeeping, not observed.
    @ObservationIgnored var statusNote: StatusNote?
    /// A data input added by the user that should be synced from timestamps once it has loaded.
    var pendingAutoSync: InputID?
    /// The files the user's last action added, whose follow-ups join its step of Undo (#867), and
    /// whether one is being folded in now. Bookkeeping, not observed.
    @ObservationIgnored var addition = FileAddition()
    @ObservationIgnored var foldingIntoAddition = false
    /// Data inputs added by the user that go into the logbook once they have loaded (#349), in the
    /// order they were added, so the project's first is entered before a file kept on its session;
    /// with whose the user said each is when they were asked (#841), `nil` for a file entered as it
    /// always was; and whether the file came from the Logbook, a session's own (#869).
    var pendingLogbook: [PendingLogbookEntry] = []
    var relinkedThroughLogbook = false
    /// As its sessions were last asked whether they list it still (#1096).
    var listed: ListedVideo?
    /// That being looked at, for a test to wait for.
    var listing: Task<Void, Never>?
    /// Following the Logbook's line-up (#930): EditorModel+Following.swift.
    var following = FollowingState()
    /// And its attribute mapping (#933): EditorModel+MappingFollowing.swift.
    var mapping = MappingFollowingState()
    /// And its laps (#934): EditorModel+LapFollowing.swift.
    var laps = LapFollowingState()

    // MARK: - Circuits

    /// A data input just added, whose circuit should be looked up once it has loaded.
    var pendingTrackLookup: InputID?

    /// A data input just added, whose file may name the track, driver and day (#74).
    var pendingDetails: InputID?

    /// The track definitions kept between projects.
    let trackLibrary = TrackLibrary.app

    /// The data input whose start/finish line is being dragged about on the track map, if any.
    ///
    /// Editing is a mode rather than always-on because the map object is draggable itself: without
    /// it, reaching for the map would grab the line and reaching for the line would move the map.
    var startFinishEditing: InputID?

    /// The last map projection built for placing a line, kept so a redraw does not rebuild it.
    /// Not observed: it is a cache, and a view that read it would redraw for nothing.
    @ObservationIgnored var cachedProjection: (key: MapProjectionKey, projection: TrackProjection)?

    /// How far each dial's or bar's value goes past its scale, and the likeliest unnamed columns,
    /// measured once rather than on every redraw (#789). A cache, so not observed.
    @ObservationIgnored var measured = MeasuredChannels()

    /// Adds an image input and an image object showing it.
    func addImage() {
        guard let url = OpenPanels.chooseImage() else { return }
        let input = Input(
            label: url.deletingPathExtension().lastPathComponent,
            source: MediaReference.make(for: url, relativeTo: fileURL),
            kind: .image(ImageInputSettings()))
        let object = DisplayObject.makeDefault(kind: .image(ImageObjectParams()), inputID: input.id, placedIn: project)
        edit("Add Image") { project in
            project.inputs.append(input)
            project.displayObjects.append(object)
        }
        selectedObjectID = object.id
    }

    /// Adds an image input without an object (for gauge faces). Returns its id.
    @discardableResult
    func addImageInput() -> InputID? {
        guard let url = OpenPanels.chooseImage() else { return nil }
        let input = Input(
            label: url.deletingPathExtension().lastPathComponent,
            source: MediaReference.make(for: url, relativeTo: fileURL),
            kind: .image(ImageInputSettings()))
        edit("Add Image") { $0.inputs.append(input) }
        return input.id
    }

    // MARK: - Playback

    func togglePlayback() { preview.togglePlayback() }
    func seek(to time: Double) { preview.seek(to: time) }
    func step(by frames: Int) { preview.step(by: frames, frameRate: project.settings.frameRate) }

    // MARK: - Compilation

    /// Rebuilds the preview after edits. Media/data are reloaded only when inputs change;
    /// object edits just swap the overlay plan.
    ///
    /// Compiles are serialised: a data import cannot be cancelled once it is running, so edits
    /// that arrive while one is in flight are coalesced into a single follow-up compile of the
    /// latest project, and a result for an outdated project is discarded.
    func scheduleCompile() {
        if compileReads != nil {
            compilePending = true
            return
        }
        // A mapping changed in the Logbook has started this over, with the copy of it in the project (#933).
        if followMappings() { return }
        // So has a line, a gate or a turn (#934).
        if followLaps() { return }
        // And a corner marked, whose copy is another since (#937).
        if followTraffic() { return }
        let (project, location) = (previewProject, self.location)
        let previous = reusableLoad ?? loaded
        compileReads = firstReads(in: project, after: previous)
        compileFailed = false
        let needsRecompile = lastCompiledProject.map { ProjectCompiler.needsRecompile(from: $0, to: project) } ?? true
        Task { [weak self] in
            guard let self else { return }
            do {
                // Importing data and probing media is CPU-heavy; keep it off the main actor.
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try await ProjectCompiler.load(project, location: location, reusing: previous)
                }.value
                reusableLoad = loaded
                await timeAddedFiles(in: loaded)
                await readAsRecorded(in: loaded)
                if project == self.previewProject {
                    self.loaded = loaded
                    do {
                        if needsRecompile || preview.compiled == nil {
                            let compiled = try await ProjectCompiler.compile(loaded)
                            preview.replace(with: compiled)
                        } else if let current = preview.compiled {
                            preview.update(with: ProjectCompiler.replan(current, for: loaded))
                        }
                        lastCompiledProject = project
                        errorMessage = nil
                    } catch ProjectCompiler.LoadError.noPlayableVideo where project.videoInputs.isEmpty {
                        // Data with no video yet has nothing to play, but its sessions are loaded
                        // and a file just added still wants its circuit and details looked up.
                        errorMessage = nil
                    }
                    // This pass first reads a file just added: what binds to it is part of adding it (#867).
                    let readsAddedFile = addedDataIsPending || mapping.takesReread()
                    followLogbook()
                    finishAddingFiles()
                    recordProjectInLogbook()
                    syncRunsToLogbook()
                    keepRunsInLogbook()
                    relinkThroughLogbook()
                    bindEmptyChannels(followingAddition: readsAddedFile)
                    // Last, after the data's follow-ups have joined its step: a step of its own (#705).
                    applyPendingFill()
                    sayWhatWasLeftOut()
                } else {
                    compilePending = true  // superseded by a newer edit
                }
            } catch {
                compileFailed = true
                sayWhatWasLeftOut()
                // An empty project has nothing to compile yet; that is not a problem to report.
                if case ProjectCompiler.LoadError.noPlayableVideo = error, project.videoInputs.isEmpty {
                    errorMessage = nil
                } else {
                    errorMessage = "\(error)"
                }
            }
            compileReads = nil
            compileEnded()
        }
    }
}

// Kept out of the class body, which SwiftLint holds to 250 lines.
extension EditorModel {
    /// Called when the window shows this editor: from now on it follows the document's changes, and answers them. One
    /// that is in no window must not. It knows nothing of what was done in this one, so it took the runs of a session
    /// back from the Logbook as soon as the driver had put the file in laps (#934).
    func followDocument() {
        guard documentSubscription == nil else { return }
        lookAtWhoseLaps()
        documentSubscription = document.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // objectWillChange fires before the mutation; read the new value on the next turn.
                DispatchQueue.main.async { self?.syncFromDocument() }
            }
        syncFromDocument()
    }

    /// Holds compiles back while `work` reads what the next one needs; it begins with what `work` gives.
    func holdCompile(
        reading files: Project,
        _ work: @escaping (ProjectCompiler.LoadedProject?) async -> ProjectCompiler.LoadedProject?
    ) {
        let known = reusableLoad ?? loaded
        compileReads = firstReads(in: files, after: known)
        Task { [weak self] in
            let read = await work(known)
            guard let self else { return }
            if let read { reusableLoad = read }
            compileReads = nil
            compilePending = false
            scheduleCompile()
        }
    }

    private func compileEnded() {
        markMappingsFollowed()
        if compilePending {
            compilePending = false
            scheduleCompile()
        }
        finishMappingCompile()
    }

    /// Called after every compile: applies a pending timestamp sync when the clocks allow it.
    func applyPendingAutoSync() {
        guard let id = pendingAutoSync, sessions[id] != nil else { return }
        pendingAutoSync = nil
        guard project.input(id)?.sync == SyncSettings() else { return }  // the user already changed it
        // The Logbook says where it is (#930, #936).
        guard !project.followsLogbook(id), !project.takesSyncFromLogbook(id) else { return }
        guard let suggestion = suggestedSync(for: id) else { return motionSyncIfClocksDisagree(id) }
        asPartOfAdding([id]) {
            updateInput(id, name: "Auto-Sync from Timestamps", byApp: true) { $0.sync = suggestion.sync }
        }
        following.byHand.appPlaced(id, at: suggestion.sync)
        statusMessage =
            "Synced \(project.input(id)?.label ?? "data") from timestamps using the \(suggestion.videoClock)."
    }

    /// The names of the data files a compile in flight is reading for the first time: the
    /// preview has nothing to show of them until it is done, and the status line says so (#870).
    var dataFilesBeingRead: [String] { compileReads ?? [] }

    /// The data files of `project` that `previous` neither read nor failed to read.
    func firstReads(in project: Project, after previous: ProjectCompiler.LoadedProject?) -> [String] {
        project.dataInputs
            .filter { previous?.sessions[$0.id] == nil && previous?.problems[$0.id] == nil }
            .map { dataFileURL(of: $0).lastPathComponent }
    }

    func addVideo() {
        let urls = OpenPanels.chooseVideos(
            title: "Add Clip", message: "Chapters of one recording are joined into one clip.")
        guard !urls.isEmpty else { return }
        addVideos(at: CameraChapters.completing(urls))
    }

}

extension EditorModel {
    /// A video has been exported from the project, now or before it was last saved: Getting
    /// Started's last step (#451). The project keeps it, so a reopened project does not ask for
    /// the export again (#793).
    var hasExported: Bool { project.exported }
}
