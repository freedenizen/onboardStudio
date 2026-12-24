import ProjectModel
import SwiftUI
import TelemetryKit

/// The attribute mapping table and the import report, in a window of their own (#192).
///
/// The table has three columns and an inspector can show one. Squeezed into a ~300 pt column each
/// row became three lines, which made a long scroll inside a longer one and got worse as the
/// vocabulary grew. Here the columns are columns, and the window can be left open beside the
/// Logbook or a video.
///
/// Laid out as a Mac utility is (#200): the level being edited is a sidebar, so the other levels
/// stay in view and the scope comes first in reading order; what is shown of it is the toolbar's
/// business, with a filter field beside it. The window remembers its scope, its view and its
/// toggles between launches.
///
/// The levels are the Logbook's — all sessions, a car, a session (#932) — and, while a video is open,
/// the video's own, which are a chain apart until #933.
struct AttributeMappingWindow: View {
    /// The scope as last chosen. Stored as text so the window can restore it; read through `place`,
    /// which falls back when what was stored no longer exists.
    @SceneStorage("attributes.scope") private var storedScope = AttributeMappingScope.global.storageValue
    /// The session or the car of the Logbook it was last opened on, kept the same way.
    @SceneStorage("attributes.subject") private var storedSubject = ""
    @SceneStorage("attributes.tab") private var storedTab: Tab = .attributes
    @SceneStorage("attributes.showAll") private var showEveryAttribute = false
    @SceneStorage("import.showAll") private var showEveryColumn = false
    @State private var filter = ""
    /// Counts Return presses in the filter, for the table to answer by focusing its first row.
    @State private var filterSubmits = 0
    @FocusState private var filterFocused: Bool
    @FocusState private var focus: AttributeFocus?
    /// Set by a request from the next step's Map Attributes…, for the table to put the keyboard on
    /// the first attribute the gauges wait for (#755).
    @State private var focusFirstWaiting = false
    @State private var sample = AttributeSample()
    @State private var typing = AttributeTyping()
    /// Its own, for a change to the Logbook's mapping before the Logbook window has been open.
    @Environment(\.undoManager) private var ownUndo

    private var active = ActiveEditor.shared
    private var router = AttributeWindowRouter.shared
    private var model = LogbookModel.shared

    enum Tab: String, CaseIterable, Identifiable {
        case attributes, report
        var id: String { rawValue }
        var title: String { self == .attributes ? "Attributes" : "Import" }
    }

    var body: some View {
        let place = place
        let candidates = readsVideo(place) ? [] : AttributeSubject.sessionsToRead(for: place.subject, in: model.entries)
        NavigationSplitView {
            AttributeScopeSidebar(
                place: place, session: subjectSession(of: place), editor: active.editor,
                selection: Binding(get: { place.scope }, set: { if let new = $0 { choose(new) } })
            )
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
        } detail: {
            content(place)
                .frame(minWidth: 740, minHeight: 400)
                .safeAreaInset(edge: .bottom, spacing: 0) { MappingReadingBar() }
                .toolbar {
                    if hasReport(place) {
                        ToolbarItem(placement: .principal) {
                            Picker("View", selection: tabSelection(place)) {
                                ForEach(Tab.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .help("Show the attribute table, or what became of each column of the file")
                            .accessibilityIdentifier("attributes.tab")
                        }
                    }
                }
                .searchable(
                    text: $filter, placement: .toolbar,
                    prompt: tab(place) == .attributes ? "Filter attributes" : "Filter columns"
                )
                .searchFocused($filterFocused)
                // Return in the filter goes to the first row it left, so ⌘F, a word, Return and a
                // column name is the whole of mapping an attribute from the keyboard.
                .onSubmit(of: .search) { filterSubmits += 1 }
        }
        .navigationSubtitle(subtitle(place))
        .focusedSceneValue(\.attributeTab, tabSelection(place))
        .focusedSceneValue(
            \.attributeShowAll, tab(place) == .attributes ? $showEveryAttribute : $showEveryColumn
        )
        .focusedSceneValue(\.attributeFilterFocus, FocusFilterAction { filterFocused = true })
        .focusedSceneValue(\.attributeRow, focusedRow(place))
        .background(undoTag(place))
        .task(id: AttributeSample.Request(candidates, mappings: model.mappings)) {
            await sample.read(candidates, model: model)
        }
        .onAppear(perform: takeRequest)
        .onAppear {
            // Brought back by the system, or opened from a video, before the Logbook has been read.
            if active.editor == nil || !storedSubject.isEmpty { model.loadIfNeeded() }
        }
        .onChange(of: router.request) { takeRequest() }
        // The car it names now is the one to go to should the session be taken out.
        .onChange(of: place.subject) { _, now in
            if let now, now.sessionID != nil { storedSubject = now.storageValue }
        }
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ place: AttributeWindowPlace) -> some View {
        switch tab(place) {
        case .report:
            if readsVideo(place) {
                if let session = videoSession(place) {
                    ImportReportTable(
                        report: session.importReport, gps: session.gpsQuality, filter: filter,
                        showEverything: $showEveryColumn)
                } else {
                    noDataFile
                }
            } else {
                AttributeSampleReport(sample: sample, filter: filter, showEverything: $showEveryColumn)
            }
        case .attributes:
            AttributeMappingGrid(
                table: table(place), filter: filter, filterSubmits: filterSubmits,
                showAll: $showEveryAttribute, focus: $focus, focusFirstWaiting: $focusFirstWaiting,
                actions: { actions(for: $0, at: place) }, typing: { typing.set($0, isTyping: $1) },
                write: { write($0, $1, at: place) })
        }
    }

    /// Says why there is nothing to show, and offers the way to fix it (#200).
    private var noDataFile: some View {
        ContentUnavailableView {
            Label("No Data File", systemImage: "waveform.path.ecg")
        } description: {
            Text(
                "The import report says what became of each column of a data file. Add one to this video to see it.")
        } actions: {
            if let editor = active.editor {
                Button("Add Data File…") { editor.addData() }
                    .accessibilityIdentifier("attributes.addData")
            }
        }
    }

    // MARK: - State

    /// What was stored, less what is not there any more: an input of a video that closed, a session
    /// taken out of the Logbook, a car no longer in the garage.
    private var place: AttributeWindowPlace {
        AttributeWindowPlace(
            subject: AttributeSubject(storageValue: storedSubject),
            scope: AttributeMappingScope(storageValue: storedScope),
            carOfSession: { id in model.entries.first { $0.id == id }?.car },
            isKnownCar: { name in
                model.cars.contains { Garage.same($0.name, name) }
                    || model.entries.contains { Garage.same($0.car, name) }
            },
            inputs: active.editor?.project.dataInputs.map(\.id))
    }

    private func subjectSession(of place: AttributeWindowPlace) -> LogbookEntry? {
        place.subject?.sessionID.flatMap { id in model.entries.first { $0.id == id } }
    }

    /// Whether the file in view is the video's: at its own levels, and for all sessions while the window
    /// is about nothing in the Logbook and the video has a file to show.
    private func readsVideo(_ place: AttributeWindowPlace) -> Bool {
        place.scope.isVideos || (place.subject == nil && active.editor?.project.dataInputs.isEmpty == false)
    }

    /// The video's data file in view: the one chosen, or the first at the wider levels.
    private func videoInput(_ place: AttributeWindowPlace) -> Input? {
        guard let project = active.editor?.project else { return nil }
        return place.scope.inputID.flatMap { project.input($0) } ?? project.dataInputs.first
    }

    private func videoSession(_ place: AttributeWindowPlace) -> TelemetrySession? {
        videoInput(place).flatMap { active.editor?.sessions[$0.id] }
    }

    private func subtitle(_ place: AttributeWindowPlace) -> String {
        if place.scope.isVideos { return active.editor?.exportBaseName ?? "" }
        return subjectSession(of: place)?.nameAndTime ?? place.subject?.car ?? ""
    }

    /// The Import tab is about a data file, so with none to speak of there is only the table.
    private func hasReport(_ place: AttributeWindowPlace) -> Bool {
        active.editor != nil || !model.entries.isEmpty
    }

    private func tab(_ place: AttributeWindowPlace) -> Tab { hasReport(place) ? storedTab : .attributes }

    private func tabSelection(_ place: AttributeWindowPlace) -> Binding<Tab> {
        Binding(get: { tab(place) }, set: { new in typing.settle { storedTab = new } })
    }

    /// Goes to another level, once a column half typed has been written to the one it was typed for.
    private func choose(_ scope: AttributeMappingScope) {
        typing.settle { storedScope = scope.storageValue }
    }

    /// Applies what a menu command or a button asked the window to show.
    private func takeRequest() {
        guard let request = router.request else { return }
        router.request = nil
        typing.settle {
            if let subject = request.subject { storedSubject = subject.storageValue }
            if let scope = request.scope { storedScope = scope.storageValue }
            storedTab = request.tab
            if request.focusesWaiting, request.tab == .attributes { focusFirstWaiting = true }
        }
        if request.subject != nil { model.loadIfNeeded() }
    }
}

// MARK: - The table, and writing it

extension AttributeMappingWindow {
    private func table(_ place: AttributeWindowPlace) -> AttributeTable {
        var table = AttributeTable(chain: chain(place))
        table.explanation = explanation(place)
        guard readsVideo(place) else {
            table.columns = sample.columns
            table.notice = sample.notice
            let name = sample.entry?.nameAndTime ?? ""
            switch sample.state {
            case .reading: table.problem = .reading(name)
            case .missing: table.problem = .missing(name)
            case .unreadable: table.problem = .unreadable(name)
            case .none, .ready: break
            }
            return table
        }
        guard let editor = active.editor else { return table }
        table.columns = editor.attributeColumns(for: videoInput(place)?.id)
        table.notice = videoSession(place).flatMap(UnnamedChannels.notice(for:))
        let mappable = Set(ChannelRole.mappableAttributes.map(\.identifier))
        table.waiting = editor.channelsWaitingForData(input: place.scope.inputID).reduce(into: [:]) {
            if mappable.contains($1.identifier) { $0[$1.identifier] = $1 }
        }
        return table
    }

    private func chain(_ place: AttributeWindowPlace) -> AttributeMappingChain {
        guard readsVideo(place) else {
            return model.mappings.chain(
                editing: place.scope, session: subjectSession(of: place)?.ownMapping ?? AttributeMappingTable(),
                car: place.subject?.car ?? "")
        }
        return AttributeMappingResolver(
            global: model.allSessionsMapping,
            project: active.editor?.project.settings.attributeMappings ?? AttributeMappingTable(),
            input: videoSettings(place)?.attributeMappings ?? AttributeMappingTable()
        ).chain(editing: place.scope)
    }

    private func videoSettings(_ place: AttributeWindowPlace) -> DataInputSettings? {
        place.scope.inputID.flatMap { active.editor?.project.input($0) }?.dataSettings
    }

    /// What this level does, and — where it covers more than one file — which file the automatic
    /// values in the table are being read from, so they are not mistaken for something true of all.
    private func explanation(_ place: AttributeWindowPlace) -> String {
        var sentences: [String] = []
        switch place.scope {
        case .global:
            sentences.append(
                "Every session and every video follows this, unless a car, a session or a video sets its own.")
        case .car:
            sentences.append("Every session in this car follows this, unless it sets its own.")
            // #933: videos take the Logbook's mapping from then on, and this goes.
            sentences.append("Videos do not follow it yet.")
        case .session:
            sentences.append("This session only, when it is the exception.")
            // #933, as above; #936 is what reads a session's other loggers.
            sentences.append("Videos do not follow it yet.")
            if subjectSession(of: place)?.furtherFiles.isEmpty == false {
                sentences.append("Its other loggers’ files are not read with it.")
            }
        case .project:
            sentences.append("This video only; its files and objects can still differ.")
            // #933: until then a video follows all sessions and nothing nearer.
            sentences.append("What a car or a session sets does not reach it yet.")
        case .input: return "This file only, when it is the exception."
        }
        if readsVideo(place) {
            if videoSession(place) != nil, let label = videoInput(place)?.label {
                sentences.append("Reading from \(label).")
            } else {
                // A column's name can still be typed, which is what a mapping for later imports needs.
                sentences.append("Open a data file to choose from its columns, or type a column’s name.")
            }
        } else if place.scope != .session, sample.state == .ready, let entry = sample.entry {
            sentences.append("Reading from \(entry.nameAndTime).")
        } else if sample.state == .none {
            sentences.append("There is no session to choose columns from; type a column’s name.")
        }
        return sentences.joined(separator: " ")
    }

    /// Writes one row at the level on show: a step of the video's Undo at its levels, and of the
    /// Logbook's at the others.
    private func write(_ role: ChannelRole, _ mapping: AttributeMapping, at place: AttributeWindowPlace) {
        switch place.scope {
        case .project:
            active.editor?.edit(LogbookEditName.changingMapping) {
                $0.settings.attributeMappings[role.identifier] = mapping
            }
        case .input(let id):
            guard var new = videoSettings(place) else { return }
            new.attributeMappings[role.identifier] = mapping
            active.editor?.updateInput(id, name: LogbookEditName.changingMapping) { $0.kind = .data(new) }
        case .global, .car, .session:
            guard let level = Self.level(place.scope, of: place.subject) else { return }
            change([LogbookMappingEdit(at: level, rows: [role.identifier: mapping])])
        }
    }

    private func change(_ edits: [LogbookMappingEdit]) {
        model.changeMappings(edits, undo: model.windowUndo ?? ownUndo)
    }

    /// Where the Logbook keeps what a level writes; `nil` for a video's.
    private static func level(_ scope: AttributeMappingScope, of subject: AttributeSubject?) -> LogbookMappingPlace? {
        switch scope {
        case .global: .allSessions
        case .car: subject?.car.map(LogbookMappingPlace.car)
        case .session: subject?.sessionID.map(LogbookMappingPlace.session)
        case .project, .input: nil
        }
    }

    // MARK: - A row's menu

    private func actions(for role: ChannelRole, at place: AttributeWindowPlace) -> AttributeRowActions {
        let targets: [AttributeRowMove.Target] =
            switch place.scope {
            case .session: place.subject?.car == nil ? [.allSessions] : [.car, .allSessions]
            case .car: [.allSessions]
            case .global, .project, .input: []
            }
        let moves = targets.compactMap { target in
            move(role, to: target, at: place).map {
                AttributeRowMove(target: target, isHeldByCar: $0 == .carSetsItsOwn)
            }
        }
        return AttributeRowActions(
            moves: moves, canClear: !chain(place).own[role.identifier].isAutomatic,
            // Worked out again once a column half typed in the row has been written.
            move: { target in
                typing.settle {
                    guard case .offered(let edits) = move(role, to: target, at: self.place) else { return }
                    change(edits)
                }
            },
            clear: { typing.settle { write(role, AttributeMapping(), at: self.place) } })
    }

    private func move(
        _ role: ChannelRole, to target: AttributeRowMove.Target, at place: AttributeWindowPlace
    ) -> LogbookMappings.Move? {
        let car = place.subject?.car ?? ""
        guard let from = Self.level(place.scope, of: place.subject) else { return nil }
        return model.mappings.move(
            role.identifier, from: from, session: subjectSession(of: place)?.ownMapping ?? AttributeMappingTable(),
            car: car, to: target == .car ? .car(car) : .allSessions)
    }

    /// The row with the keyboard, for Edit ▸ Attribute Row.
    private func focusedRow(_ place: AttributeWindowPlace) -> AttributeRowActions? {
        guard tab(place) == .attributes else { return nil }
        switch focus {
        case .source(let identifier), .threshold(let identifier):
            return ChannelRole(identifier: identifier).map { actions(for: $0, at: place) }
        case nil: return nil
        }
    }

    // MARK: - Undo

    /// Edit ▸ Undo here takes back the last change to the level on show: the video's document has its
    /// own, and the Logbook's are steps of the Logbook window's (#932).
    private func undoTag(_ place: AttributeWindowPlace) -> DocumentWindowTag {
        let isVideos = place.scope.isVideos
        let typing = typing
        return DocumentWindowTag(
            stamp: [isVideos, focus != nil],
            manager: {
                if typing.hasTyping { return nil }
                return isVideos ? ActiveEditor.shared.editor?.undoManager : LogbookModel.shared.windowUndo
            },
            found: { typing.window = $0 })
    }
}

extension AttributeMappingWindow {
    static let windowID = "attributes"

    /// Opens the window on a session of the Logbook: on its car's mapping, since a logger's wiring
    /// belongs to the car, and on its own when it names none (#932).
    static func open(_ openWindow: OpenWindowAction, entry: LogbookEntry, tab: Tab = .attributes) {
        let subject = AttributeSubject(entry)
        open(openWindow, subject: subject, scope: subject.openingScope, tab: tab)
    }

    static func open(_ openWindow: OpenWindowAction, car: String) {
        open(openWindow, subject: .car(car), scope: .car)
    }

    /// Opens the window on `scope` and `tab`. The scope is the selected data input's when there is
    /// one, because that is the file the user was looking at when they asked. With no `subject` the
    /// window stays on the session or the car it was last opened on.
    static func open(
        _ openWindow: OpenWindowAction, subject: AttributeSubject? = nil, scope: AttributeMappingScope? = nil,
        tab: Tab = .attributes,
        focusesWaiting: Bool = false
    ) {
        AttributeWindowRouter.shared.request = AttributeWindowRouter.Request(
            subject: subject, scope: scope, tab: tab, focusesWaiting: focusesWaiting)
        openWindow(id: windowID)
    }

    /// The scope to open on from an editor: its selected data input, or the project.
    static func scope(for editor: EditorModel?) -> AttributeMappingScope? {
        guard let editor else { return nil }
        if let input = editor.selectedInput, input.kind.isData { return .input(input.id) }
        return .project
    }
}
