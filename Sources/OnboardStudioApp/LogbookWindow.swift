import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit
import UniformTypeIdentifiers

/// The logbook as the app holds it, for the window (#347): read once, re-read after anything
/// that writes to it, so the table never shows a stale season.
@MainActor @Observable final class LogbookModel {
    static let shared = LogbookModel()

    private init() {
        definitionsObserver = NotificationCenter.default.addObserver(
            forName: .trackDefinitionsChanged, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackDefinitionsChanged() }
        }
        watchMappingForAllSessions()
    }

    private(set) var entries: [LogbookEntry] = []
    /// The track days (#392), newest first; every entry is on one once `reload` has run.
    private(set) var days: [TrackDay] = []
    private(set) var cars: [Car] = []
    /// Whether the garage could be read: if not, no video takes a car's mapping from it (#933).
    private(set) var knowsCars = true
    /// `reload` has read the logbook at least once.
    private(set) var hasLoaded = false
    /// Fill In Weather is under way (#560).
    var isLookingUpWeather = false
    /// Sessions whose weather this run has asked for, so a failed request is not repeated on every
    /// reload; the next launch asks again.
    @ObservationIgnored var weatherAttempted: Set<UUID> = []
    /// Sessions whose figures this run has read again (#753), so one whose file is gone is not
    /// tried on every reload.
    @ObservationIgnored var figuresAttempted: Set<UUID> = []
    /// Clips whose cut-off time this run has read again from the file (#971), and could not keep.
    @ObservationIgnored var clipTimesAttempted: Set<UUID> = []
    /// The attribute mapping for all sessions, as Settings has it now (#931), for the views to read.
    var allSessionsMapping = AttributeMappingTable.inSettings()
    /// Sessions waiting to be read again for the mapping in force for them now (#931).
    var mappingReading = MappingReadingQueue()
    @ObservationIgnored lazy var mappingReader = makeMappingReader()
    @ObservationIgnored lazy var figureWriter = makeFigureWriter()
    /// What each session was last read with, and so which ones a change of mapping reaches (#931).
    @ObservationIgnored var readings = LogbookReadings()
    /// Counts what changes with a mapping, sessions and then figures: what a window made of them is made again.
    var readingsDropped = 0
    /// Edit ▸ Undo in the Attributes window, at the Logbook's levels (#932).
    @ObservationIgnored lazy var mappingUndo = makeMappingUndo()
    /// What the Attributes window is about, which stays with its car when that is renamed (#932).
    var attributeSubject = FollowedSubject()
    @ObservationIgnored var settingsObserver: (any NSObjectProtocol)?
    /// The turns each session's grip was last read again for this run (#907), by `TurnsKey`.
    @ObservationIgnored var turnsAttempted: [UUID: String] = [:]
    /// Hears a track definition saved or removed, wherever it was (#907).
    @ObservationIgnored private var definitionsObserver: (any NSObjectProtocol)?
    /// The plan kept for each circuit (#330), by its catalogue id: what its card shows (#460).
    var plans: [String: NextSessionPlan] = [:]
    /// Every track definition kept, read with the plans: the configurations named at each circuit
    /// (#549).
    var trackDefinitions: [TrackDefinition] = []
    /// The circuit whose turns are being named on its card (#550).
    var turnNaming: TurnNamingRequest?
    /// The circuit whose edges are on show in Track Edges… (#918).
    var trackEdges: TrackEdgesRequest?
    /// The session whose start/finish is being set (#934), those being timed again, and those this run has
    /// looked for what timed them.
    var startFinish: StartFinishRequest?
    /// The one to be set once the import's report is off the window.
    var startFinishNext: StartFinishRequest?
    var retiming: Set<UUID> = []
    var timingSearch: [UUID: TimingSearch] = [:]
    let configurations = ConfigurationChoices()
    @ObservationIgnored lazy var circuitRetimer = makeCircuitRetimer()
    /// What a circuit's card or the File menu is to do to its definition, asked about first (#934).
    var circuitQuestion: CircuitQuestion?
    @ObservationIgnored var circuitDefinitions = CircuitDefinitionAsking()
    /// Circuits' edges are being measured, one after another (#918), and what this run has tried.
    @ObservationIgnored var isMeasuringEdges = false
    @ObservationIgnored var edgesAttempted: Set<String> = []
    /// The lines that did not time the laps of a measuring tried (#981), by its attempt: with others it is due again.
    @ObservationIgnored var edgesWithoutLaps: [String: [UUID: LapLines]] = [:]
    /// The laps edges were last measured from (#956), so that measuring again does not read their files again.
    @ObservationIgnored var edgeLaps = MadeFromSessions<EdgeLapsKey, EdgeMeasurement.Reading>()
    /// The lines that did not time the laps of a session held without them, and of those whose figures
    /// and whose corners were for that not read again this run (#981).
    @ObservationIgnored var sessionLines = LapLinesTried()
    @ObservationIgnored var figureLines = LapLinesTried()
    @ObservationIgnored var cornerLines = LapLinesTried()
    /// What the driver is aiming for at each circuit (#461).
    var goals: [Goal] = []
    /// The Logbook window's Undo, for a Logbook edit made in another window: a plan saved for the
    /// circuit in the Coaching window is a step of it, as the card's own edits are (#543).
    @ObservationIgnored weak var windowUndo: UndoManager?
    /// New Track Day Here… on a circuit's card: the circuit the sheet begins with (#460).
    var newDayCircuit: String?
    /// Sessions read in for coaching references (#352), by entry, kept for the app's life.
    var sessions: [UUID: TelemetrySession] = [:]
    /// Files on their way into the logbook, shown by the window's sheet (#393).
    var trackDayRequest: TrackDayRequest?
    /// File ▸ New Track Day… asked for the sheet (#393).
    var newDayRequested = false
    /// The Logbook's tour (#452): which callout is up, if any; and where the sidebar ends (#761).
    var tourStep: Int?
    var sidebarEdge: CGFloat?
    /// Show Trends or Show Season in an import's report (#459), for the window to go to.
    var requestedView: ImportProgress.Destination?
    /// Line Up… was chosen (#929): the window goes to the session's laps, which take it from there.
    var lineUpRequest: ClipLineUpRequest?
    /// The day chosen in the sidebar, for the Testing menu and the ways in.
    private(set) var selectedDay: TrackDay?
    /// The years of the sidebar's Track Days that are folded open, once there is more than one.
    /// Choosing a day opens its year (#485); folding is otherwise the user's.
    var openYears: Set<Int> = []

    /// The sidebar chose `day`, or none. Its year is opened, so the row that is selected is not
    /// folded out of sight when the logbook comes to span a second year (#485).
    func choose(_ day: TrackDay?) {
        selectedDay = day
        if let year = day?.year { openYears.insert(year) }
    }

    @ObservationIgnored var carComparisons = MadeFromSessions<String, CarVersusCar>()

    func reload() {
        let logbook = AppLogbook.shared
        // Entries from before days existed are put on one, by their date and circuit.
        try? logbook.ensureDays()
        entries = logbook.entries()
        days = logbook.days()
        // A name put right on a day or a session leaves the garage with it, unless it has notes (#490).
        try? logbook.tidyGarage(entries: entries, days: days)
        let garage = logbook.carsIfReadable()
        (cars, knowsCars) = (garage ?? [], garage != nil)
        reloadPlans()
        goals = logbook.goals()
        hasLoaded = true
        lookUpNewWeather()
        fetchNewAerialPhotos()
        measureNewEdges()
        // First, as it tells the next what it will read.
        readForMappings()
        readFiguresAgain()
        readClipTimesAgain()
    }

    // MARK: - Into a project

    /// A new project with the session's data file, its clips and `template` (#394), showing
    /// `then` once it is open (#396).
    func openAsProject(_ entry: LogbookEntry, template: ProjectTemplate?, then: LogbookOpenRequest.Then? = nil) {
        guard entry.resolveFile() != nil else { return }
        PendingLogbookOpen.shared.request = LogbookOpenRequest(
            entry: entry, clips: clipFiles(of: entry), template: template, then: then)
        NSDocumentController.shared.newDocument(nil)
    }

    /// Shows `entry` as it was just written, without reading the whole logbook again.
    func replaceEntry(with entry: LogbookEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
    }

    /// Shows `day` as it was just written, without reading the whole logbook again.
    func replaceDay(with day: TrackDay) {
        if let index = days.firstIndex(where: { $0.id == day.id }) { days[index] = day }
    }

    /// The clips of the session's day that are its picture, in the order they were recorded.
    func clips(of entry: LogbookEntry) -> [ClipRecord] {
        let clips = days.first { $0.id == entry.trackDayID }?.clips.filter { $0.sessionID == entry.id } ?? []
        return clips.sorted { ($0.recordedAt ?? .distantPast, $0.path) < ($1.recordedAt ?? .distantPast, $1.path) }
    }

    /// The clips whose first file still exists, each with its files that do, chapters after their first.
    func clipFiles(of entry: LogbookEntry) -> [LogbookOpenRequest.Clip] {
        clips(of: entry).compactMap { clip in
            guard let first = clip.resolveFile() else { return nil }
            let chapters = clip.chapterPaths.map { URL(fileURLWithPath: $0) }
            return LogbookOpenRequest.Clip(
                record: clip, files: [first] + chapters.filter { FileManager.default.fileExists(atPath: $0.path) })
        }
    }

    /// The built-in templates and the user's own, as New Video from Template offers them.
    static func templates() -> [ProjectTemplate] {
        ProjectTemplate.builtIn + TemplateLibrary.app.entries().compactMap { try? TemplateLibrary.app.load($0) }
    }

    /// The template the last New Video used (Classic Dash to begin with), `nil` for blank.
    static func lastTemplate() -> ProjectTemplate? {
        let name = UserDefaults.standard.string(forKey: "logbook.projectTemplate") ?? "Classic Dash"
        return templates().first { $0.name == name }
    }
}

/// Every track day in one place (#347): a sidebar of circuits, cars and years, a sortable,
/// searchable table of sessions, and a detail pane with the laps and the way into a project.
struct LogbookWindow: View {
    static let windowID = "logbook"

    /// Sessions, or the trends across visits (#353).
    @State var view: LogbookView = .sessions

    enum LogbookView: String, CaseIterable, Identifiable {
        case sessions, trends, season
        /// The selected session's laps as data (#556).
        case analysis
        var id: String { rawValue }
        var title: String {
            switch self {
            case .sessions: "Sessions"
            case .trends: "Trends"
            case .season: "Season"
            case .analysis: "Analysis"
            }
        }
    }
    @State var scope: LogbookScope = .all
    /// How the toolbar shows its items, which sets the list's narrowest width (#809).
    @State var toolbarDisplayMode: NSToolbar.DisplayMode = .default
    /// The room a day's unfolded clips may take in the column (#758).
    @State var columnRoom = LogbookColumnRoom()
    @State private var search = ""
    /// The sessions selected: several at once, to correct a mistaken import in one go (#454).
    @State var selection: Set<UUID> = []
    @State private var sortOrder = [KeyPathComparator(\LogbookEntry.dateOrder, order: .reverse)]
    /// The car header's Rename… (#490).
    @State var renamingCar: CarRename?
    /// The window's, for the Logbook's edits to be steps of Edit ▸ Undo (#454).
    @Environment(\.undoManager) var undoManager
    /// Getting Started in the detail column, and what it remembers (#452).
    @AppStorage(Preferences.showLogbookGettingStarted.key) var showGettingStarted = true
    @AppStorage(Preferences.logbookCoached.key) var coached = false
    @AppStorage(Preferences.logbookSawProgress.key) var sawProgress = false
    @AppStorage(Preferences.logbookTourSeen.key) private var tourSeen = false
    /// What the last export or import did, under the table (#350).
    @State var message: String?
    /// The session Export Telemetry… is writing (#563).
    @State var exportingTelemetry: LogbookEntry?
    /// Files are being dragged over the window (#468).
    @State var isDropTarget = false
    @Environment(\.openWindow) var openWindow
    @Bindable var model = LogbookModel.shared
    var active = ActiveEditor.shared
    /// The toolbar's search field and the table of sessions have the keyboard: Edit ▸ Find
    /// Sessions puts it in the one, and Session ▸ Remove from Logbook… takes ⌘⌫ only from the
    /// other (#450).
    @FocusState var searchFocused: Bool
    @FocusState var sessionsFocused: Bool
    /// Settings ▸ Units, observed: a figure the window works out in a unit — the detail's Grip
    /// line, the car's grip, the circuit's goals, the table's conditions — follows a change at
    /// once rather than when another session is chosen (#758).
    var units = AppUnits()

    static func open(_ openWindow: OpenWindowAction) { openWindow(id: windowID) }

    var body: some View {
        browser
            .overlay { if isDropTarget { dropHighlight } }
            .overlay { LogbookTourOverlay(model: model) }
            .background(LogbookPlaceKeeper(scope: $scope, view: $view, selection: $selection))
            // Among the Window menu's open windows, by its name, though its title is not in the
            // toolbar (#758).
            .background(WindowsMenuListing())
            // The session, the view and the window's actions, for the menu bar (#450).
            .focusedSceneValue(\.logbook, commandContext)
            .sheet(item: $model.trackDayRequest, onDismiss: model.showStartFinishNext) { request in
                TrackDayImportSheet(editor: active.editor, request: request, undo: undoManager, home: .logbook)
                    .onDisappear { model.reload() }
            }
            .sheet(
                isPresented: $model.newDayRequested, onDismiss: { model.newDayCircuit = nil },
                content: {
                    NewTrackDaySheet(
                        knownCars: model.knownCars,
                        knownCircuits: LogbookFilter.typedCircuits(in: model.entries, days: model.days),
                        lastDay: model.days.first, circuitKey: model.newDayCircuit, create: create)
                }
            )
            .modifier(carSheets)
            .modifier(circuitSheets)
            .sheet(item: $exportingTelemetry) { entry in
                ExportTelemetrySheet(entry: entry) { message = $0 }
            }
            .onAppear {
                model.reload()
                // Once, as the editor's is: the app opens here (#452).
                if !tourSeen {
                    tourSeen = true
                    model.tourStep = 0
                }
            }
            .onChange(of: undoManager, initial: true) { model.windowUndo = undoManager }
            .onChange(of: view) { if view == .trends || view == .season { sawProgress = true } }
            .onChange(of: scope, initial: true) { model.choose(selectedDay) }
            .onChange(of: model.days) { followTheChosenDay() }
            .onChange(of: carRows) { followTheChosenCar() }
            .onChange(of: model.requestedView, initial: true) { showRequestedView() }
            .onChange(of: model.lineUpRequest, initial: true) { showRequestedLineUp() }
            .onDrop(of: [.fileURL], isTargeted: $isDropTarget) { providers in
                let day = selectedDay
                Task { @MainActor in
                    let urls = await Self.urls(from: providers)
                    if !urls.isEmpty { model.trackDayRequest = TrackDayRequest(urls: urls, day: day) }
                }
                return true
            }
    }

    /// Three columns, as Mail has (#503): the sidebar and what it narrows, the sessions — or their
    /// trends, or the season — and the session chosen. The toolbar follows the columns, so the
    /// list's buttons stay over the list and New Video over the session, however wide the
    /// session is dragged. The session was a pane of an `HSplitView` beside a two-column split
    /// view (#448), and the toolbar, laid out across the window, ran under its edge. The split view
    /// does not keep the session's width; the keeper in the column puts it back (#483).
    private var browser: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 280)
        } content: {
            content
                .frame(minWidth: sessionsColumnMinimum, minHeight: 420)
                .navigationSplitViewColumnWidth(min: sessionsColumnMinimum, ideal: 660)
                .background(ToolbarDisplayModeReader { toolbarDisplayMode = $0 })
                .safeAreaInset(edge: .bottom, spacing: 0) { LogbookActivityBars() }
                .toolbar(id: "logbook") { logbookToolbar }
                .searchable(text: $search, placement: .toolbar, prompt: "Circuit, car, driver, notes")
                .searchFocused($searchFocused)
        } detail: {
            Group {
                if let entry = shownEntry {
                    detail(of: entry)
                } else if selectedEntries.count > 1 {
                    selectionDetail
                } else if showGettingStarted {
                    // Finished, it stays with a last line until hidden, and Help ▸ Show Getting
                    // Started brings it back (#891): it used to go without a word, for good.
                    LogbookGettingStartedView(
                        steps: gettingStarted, perform: performGettingStarted, hide: { showGettingStarted = false })
                } else {
                    ContentUnavailableView(
                        "No Session Selected", systemImage: "flag.checkered",
                        description: Text("Choose a session to see its laps and conditions, and what to do with it."))
                }
            }
            .navigationSplitViewColumnWidth(
                min: LogbookDetailWidth.range.lowerBound, ideal: LogbookDetailWidth.range.lowerBound,
                max: LogbookDetailWidth.range.upperBound
            )
            .background(LogbookDetailWidthKeeper())
            .toolbar(id: "logbook.session") { sessionToolbar }
        }
        // No "Logbook" in the toolbar: the title, the view picker and the list's buttons needed
        // about 560 points, more than the list's column has in the narrowest window, so AppKit
        // pushed Add Files and Export over the session's edge (#503). The window keeps its title
        // for the Window menu and Mission Control; the sidebar and the view picker say where you are.
        .toolbar(removing: .title)
    }

    // MARK: - Table and detail

    var shown: [LogbookEntry] {
        LogbookFilter.apply(model.entries, scope: scope, search: search).sorted(using: sortOrder)
    }

    /// The session whose detail is on screen: the one selected, while it is one of the sessions
    /// the sidebar and the search let through, on Trends and the Season too (#503). A session the
    /// sidebar or the search has taken out of the table has no detail and no buttons to press
    /// (#457). What New Video in the toolbar is about, too (#449).
    var shownEntry: LogbookEntry? {
        guard selection.count == 1, let entry = model.entries.first(where: { selection.contains($0.id) }),
            LogbookFilter.matches(entry, scope: scope), LogbookFilter.matches(entry, search: search)
        else { return nil }
        return entry
    }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    /// A session opened from Trends or the Season: selected among the sessions, with whatever
    /// would keep it out of the table — the sidebar's choice, a search — put aside.
    func show(_ id: UUID) {
        if let entry = model.entries.first(where: { $0.id == id }) {
            if !LogbookFilter.matches(entry, scope: scope) { scope = .all }
            if !LogbookFilter.matches(entry, search: search) { search = "" }
        }
        selection = [id]
        view = .sessions
    }

    @ViewBuilder private var content: some View {
        if model.entries.isEmpty, model.days.isEmpty, let filling = ImportRuns.shared.filling {
            ImportFillingView(run: filling)
        } else if model.entries.isEmpty, model.days.isEmpty {
            ContentUnavailableView {
                Label("No Track Days Yet", systemImage: "book.closed")
            } description: {
                Text(
                    "The logbook keeps every track day: where and when, the car, every session and its laps. "
                        + "Begin a day, or add a day's files or folders.")
            } actions: {
                Button("New Track Day…") { model.newDayRequested = true }
                    .accessibilityIdentifier("logbook.empty.newTrackDay")
                Button("Add Files…", action: addFiles).accessibilityIdentifier("logbook.empty.addFiles")
                Button("New Video") { NSDocumentController.shared.newDocument(nil) }
                    .accessibilityIdentifier("logbook.empty.newProject")
            }
        } else if view == .season {
            SeasonView(
                entries: model.entries, plans: (active.editor?.trackLibrary ?? TrackLibrary.app).all(),
                goals: model.goals, scope: $scope, days: model.days, sidebarCars: carRows, onOpen: show)
        } else if view == .analysis {
            LogbookAnalysisView(entry: selectedEntries.count == 1 ? selectedEntries.first : nil, showDay: showDay(of:))
        } else if view == .trends {
            LogbookTrendsView(
                entries: model.entries, circuitKey: trendsCircuit?.id, circuitTitle: trendsCircuit?.title ?? "",
                goals: model.goals, sidebarCar: selectedCar, onOpen: show)
        } else {
            VStack(spacing: 0) {
                if let day = selectedDay {
                    TrackDayHeader(
                        day: day, sessions: model.entries.filter { $0.trackDayID == day.id },
                        save: { changed in
                            // Not a day removed while its field was being typed in (#758).
                            if model.days.contains(where: { $0.id == changed.id }) {
                                model.saveDay(changed, undo: undoManager)
                            }
                        },
                        saveNotingSetup: { changed in
                            if model.days.contains(where: { $0.id == changed.id }) {
                                model.saveDay(changed, noteSetup: true, undo: undoManager)
                            }
                        },
                        addSessions: addFiles, remove: { removeDay(day) },
                        knownCircuits: LogbookFilter.typedCircuits(in: model.entries, days: model.days),
                        room: columnRoom
                    )
                    // A header of its own for each day: what was typed in one goes to it when
                    // another is chosen, never to the next (#758).
                    .id(day.id)
                    Divider()
                }
                VStack(spacing: 0) {
                    carHeader
                    circuitCard
                    lapReadingOffer
                    weatherOffer
                }
                // What stands between a day's header and its sessions, for its clips (#758).
                .onGeometryChange(for: Double.self) {
                    $0.size.height
                } action: {
                    columnRoom.setBetween($0)
                }
                if shown.isEmpty, isSearching {
                    // Not an empty striped table (#457).
                    ContentUnavailableView.search(text: search).frame(maxHeight: .infinity)
                } else if shown.isEmpty, selectedCar != nil {
                    noSessionsInTheCar.frame(maxHeight: .infinity)
                } else {
                    LogbookTable(
                        entries: shown, bests: PersonalBests.badges(in: model.entries),
                        sessionNumbers: LogbookEntry.sessionNumbers(in: model.entries),
                        temperature: units.temperature,
                        selection: $selection, sortOrder: $sortOrder
                    ) { ids in sessionMenu(for: ids) }
                    .focused($sessionsFocused)
                    // For the day's unfolded clips to keep three sessions in view (#758).
                    .onAppear { columnRoom.setHasTable(true) }
                    .onDisappear { columnRoom.setHasTable(false) }
                    // A click on a session gives the sessions the keyboard, as it does by itself on
                    // macOS 26 and not on macOS 27 (#509).
                    .background(TableClick(onRow: { sessionsFocused = true }))
                }
                if let message {
                    VStack(spacing: 0) {
                        Divider()
                        Text(message).font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                            .accessibilityIdentifier("logbook.message")
                    }
                    .onGeometryChange(for: Double.self) {
                        $0.size.height
                    } action: {
                        columnRoom.setBelow($0)
                    }
                    .onDisappear { columnRoom.setBelow(0) }
                }
            }
            // The column's own height, which nothing in it changes, and the space the day's list
            // is placed in (#758).
            .coordinateSpace(.named(LogbookColumnRoom.space))
            .onGeometryChange(for: Double.self) {
                $0.size.height
            } action: {
                columnRoom.setColumn($0)
            }
        }
    }
}
