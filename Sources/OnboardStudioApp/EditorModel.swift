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
    private var reusableLoad: ProjectCompiler.LoadedProject?
    /// While a compile is in flight, the names of the data files it reads for the first time
    /// (`dataFilesBeingRead`); `nil` with none in flight.
    private(set) var compileReads: [String]?
    private var compilePending = false
    private var lastCompiledProject: Project?
    private var documentSubscription: AnyCancellable?

    /// Observed mirror of `document.project`. The document is an `ObservableObject`, which
    /// `@Observable` views do not track, so every document change (edits, undo, redo, revert)
    /// is copied here and triggers a recompile.
    private(set) var project: Project

    init(document: ProjectDocument, fileURL: URL?) {
        self.document = document
        self.fileURL = fileURL
        project = document.project
        documentSubscription = document.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // objectWillChange fires before the mutation; read the new value on the next turn.
                DispatchQueue.main.async { self?.syncFromDocument() }
            }
        preview.onTimeChange = { [weak self] _ in self?.playheadDidMove() }
        followPlayhead()
    }

    func syncFromDocument() {
        guard document.project != project else { return }
        project = document.project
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
    /// Following the Logbook's line-up (#930): EditorModel+Following.swift.
    var following = FollowingState()
    /// And its attribute mapping (#933): EditorModel+MappingFollowing.swift.
    var mapping = MappingFollowingState()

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

    /// Called after every compile: names the circuit a freshly added file was recorded at and,
    /// if that circuit has a saved definition, applies its start/finish line and sectors.
    ///
    /// **Only for a file the user just added.** Opening a saved project must never do this, or a
    /// definition saved last week would silently change how a project renders today.
    func applyPendingTrackDefinition() {
        guard let id = pendingTrackLookup, let session = sessions[id] else { return }
        pendingTrackLookup = nil
        // Part of adding the file, in its step of Undo (#867).
        asPartOfAdding([id]) { applyTrackDefinition(to: id, session: session) }
        asPartOfAdding([id]) { bindCircuitEdges(to: id) }
    }

    private func applyTrackDefinition(to id: InputID, session: TelemetrySession) {
        // The file's own gates outrank both a saved definition and anything derived from the
        // trace: the logger recorded where the line actually is, and no guess beats that (#71).
        if applyLapGeometry(of: session, to: id) { return }
        guard let match = CircuitCatalog.identify(session) else { return }
        // Which configuration it drove, from where its turns are (#549); the unnamed one if unclear.
        let configuration = ConfigurationMatch.configuration(
            of: session, among: trackLibrary.configurations(of: match.circuit.id))
        let key = CircuitKey.make(match.circuit.id, configuration: configuration)
        // A definition that only keeps a plan says nothing of the circuit's shape (#458).
        guard let definition = trackLibrary.definition(id: key), definition.hasGeometry else {
            updateInput(id, name: "Identify Circuit") {
                guard case .data(var settings) = $0.kind else { return }
                settings.circuitID = match.circuit.id
                settings.configuration = configuration
                $0.kind = .data(settings)
            }
            // A file that brought no laps of its own would otherwise open with nothing to time
            // against, leaving the driver to author a line from six decimal places. Only ever for
            // a file just added, and only when there is nothing to overrule.
            let recognised = "Recognised \(match.circuit.displayName)."
            if session.laps.isEmpty, suggestStartFinish(for: id) {
                statusMessage = recognised + " " + (statusMessage ?? "")
            } else {
                statusMessage = recognised
            }
            return
        }
        updateInput(id, name: "Apply Track Definition") {
            guard case .data(var settings) = $0.kind else { return }
            settings.circuitID = match.circuit.id
            settings.configuration = configuration
            if let line = definition.startFinish { settings.lapLine = line }
            settings.sectors = definition.sectors
            settings.cornerLabels = definition.cornerLabels
            settings.turnNames = definition.turnNames
            settings.turnsSetByHand = definition.turnsSetByHand
            $0.kind = .data(settings)
        }
        let place = CircuitKey.title(definition.name, configuration: configuration)
        // One kept for its sectors or its turns alone (#934) gives a file without laps nothing to time it by.
        if definition.startFinish == nil, session.laps.isEmpty, suggestStartFinish(for: id) {
            statusMessage = "Recognised \(place). " + (statusMessage ?? "")
            return
        }
        statusMessage = "Recognised \(place) and used your saved \(definition.setupWords)."
    }

    /// The circuit a data input is at: what the project recorded, else what the file looks like.
    func circuit(for id: InputID) -> CircuitCatalog.Match? {
        guard let session = sessions[id] else { return nil }
        if case .data(let settings) = project.input(id)?.kind, let recorded = settings.circuitID,
            let circuit = CircuitCatalog.circuit(id: recorded)
        {
            return CircuitCatalog.match(circuit, to: session)
        }
        return CircuitCatalog.identify(session)
    }

    /// Saves this input's start/finish line and sectors against its circuit, for next time.
    func saveTrackDefinition(for id: InputID) {
        guard case .data(let settings) = project.input(id)?.kind, let match = circuit(for: id) else { return }
        let definition = TrackDefinition(
            circuitID: match.circuit.id, configuration: settings.configuration, name: match.circuit.name,
            latitude: match.circuit.latitude,
            longitude: match.circuit.longitude, startFinish: settings.lapLine, sectors: settings.sectors,
            cornerLabels: settings.cornerLabels, turnNames: settings.turnNames,
            turnsSetByHand: settings.turnsSetByHand)
        do {
            try trackLibrary.saveSetup(definition)
            statusMessage = "Saved the start/finish, sectors and turn names for \(definition.title)."
        } catch {
            statusMessage = "Could not save the track: \(error.localizedDescription)"
        }
    }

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
        let (project, location) = (previewProject, self.location)
        let previous = reusableLoad ?? loaded
        compileReads = firstReads(in: project, after: previous)
        let needsRecompile = lastCompiledProject.map { ProjectCompiler.needsRecompile(from: $0, to: project) } ?? true
        Task { [weak self] in
            guard let self else { return }
            do {
                // Importing data and probing media is CPU-heavy; keep it off the main actor.
                let loaded = try await Task.detached(priority: .userInitiated) {
                    try await ProjectCompiler.load(project, location: location, reusing: previous)
                }.value
                reusableLoad = loaded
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
                    relinkThroughLogbook()
                    bindEmptyChannels(followingAddition: readsAddedFile)
                    // Last, after the data's follow-ups have joined its step: a step of its own (#705).
                    applyPendingFill()
                } else {
                    compilePending = true  // superseded by a newer edit
                }
            } catch {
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
        guard !project.followsLogbook(id) else { return }  // the Logbook says where it is (#930)
        guard let suggestion = suggestedSync(for: id) else { return motionSyncIfClocksDisagree(id) }
        asPartOfAdding([id]) { updateInput(id, name: "Auto-Sync from Timestamps") { $0.sync = suggestion.sync } }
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

    func forgetTrackDefinition(for id: InputID) {
        guard let match = circuit(for: id) else { return }
        try? trackLibrary.remove(id: trackKey(for: id) ?? match.circuit.id)
        statusMessage = "Forgot the saved settings for \(match.circuit.name)."
    }

}

extension EditorModel {
    /// A video has been exported from the project, now or before it was last saved: Getting
    /// Started's last step (#451). The project keeps it, so a reopened project does not ask for
    /// the export again (#793).
    var hasExported: Bool { project.exported }
}
