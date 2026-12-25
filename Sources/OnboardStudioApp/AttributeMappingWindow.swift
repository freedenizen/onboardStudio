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
    /// How many of the renames there have been `storedSubject` was written after: it follows the rest.
    @State private var renamesFollowed = LogbookModel.shared.carRenames.count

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
        // Once for the whole pass: every row asks what its level and those above it say.
        let mappings = model.mappings
        let candidates = sessionsToRead(place)
        NavigationSplitView {
            AttributeScopeSidebar(
                place: place, session: subjectSession(of: place), editor: active.editor,
                selection: Binding(get: { place.scope }, set: { if let new = $0 { choose(new) } })
            )
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 300)
        } detail: {
            content(place, mappings)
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
        .focusedSceneValue(\.attributeRow, focusedRow(place, mappings))
        .background(undoTag(place))
        .task(id: AttributeSampleRequest(candidates, mappings: mappings)) {
            await sample.read(candidates, model: model)
        }
        .onDisappear { sample.stop() }
        .onAppear {
            takeRequest()
            // Brought back by the system, or opened from a video, before the Logbook has been read.
            model.loadIfNeeded()
        }
        .onChange(of: router.request) { takeRequest() }
        .onChange(of: place.subject, keepSubject)
    }

    // MARK: - Content

    @ViewBuilder
    private func content(_ place: AttributeWindowPlace, _ mappings: LogbookMappings) -> some View {
        if let loss = place.loss {
            AttributeLevelGone(loss: loss)
        } else {
            view(place, mappings)
        }
    }

    @ViewBuilder
    private func view(_ place: AttributeWindowPlace, _ mappings: LogbookMappings) -> some View {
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
                AttributeSampleReport(
                    sample: sample, car: place.subject?.car, filter: filter, showEverything: $showEveryColumn)
            }
        case .attributes:
            let table = table(place, mappings)
            let drawn = Drawn(level: level(place), renames: model.carRenames.count)
            AttributeMappingGrid(
                table: table, filter: filter, filterSubmits: filterSubmits,
                showAll: $showEveryAttribute, focus: $focus, focusFirstWaiting: $focusFirstWaiting,
                actions: { actions(for: $0, at: place, mappings, chain: table.chain) },
                typing: { typing.set($0, isTyping: $1) }, write: { write($0, $1, in: drawn) }
            )
            // Another video in front is another table: nothing typed for the last one is left in it.
            .id(place.scope?.isVideos == true ? active.editor.map(ObjectIdentifier.init) : nil)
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

    /// The session or the car the window is about, by the names cars have now.
    private var subject: AttributeSubject? {
        AttributeSubject(storageValue: storedSubject)?.following(model.carRenames.dropFirst(renamesFollowed))
    }

    /// What was stored, less what is not there any more: an input of a video that closed, a session
    /// taken out of the Logbook, a car no longer in the garage.
    private var place: AttributeWindowPlace {
        let subject = subject
        return AttributeWindowPlace(
            subject: subject, scope: AttributeMappingScope(storageValue: storedScope),
            // Until the Logbook has been read, everything is taken to be as it was.
            carOfSession: { id in
                model.hasLoaded ? model.entries.first { $0.id == id }?.car : subject?.car ?? ""
            },
            isKnownCar: { name in
                !model.hasLoaded || model.cars.contains { Garage.same($0.name, name) }
                    || model.entries.contains { Garage.same($0.car, name) }
            },
            inputs: active.editor?.project.dataInputs.map(\.id))
    }

    /// Remembers the car a session names now and the name a car has now. Not while the level chosen has
    /// gone: which it was is what the window has to say. Nor the car of a session taken out, which comes
    /// back with Undo.
    private func keepSubject() {
        let place = place
        guard place.scope != nil, let now = place.subject, now.sessionID == subject?.sessionID else { return }
        storedSubject = now.storageValue
        renamesFollowed = model.carRenames.count
    }

    private func subjectSession(of place: AttributeWindowPlace) -> LogbookEntry? {
        place.subject?.sessionID.flatMap { id in model.entries.first { $0.id == id } }
    }

    /// Whether the file in view is the video's: at its own levels, and for all sessions while a video is
    /// open and the window is about nothing in the Logbook.
    private func readsVideo(_ place: AttributeWindowPlace) -> Bool {
        place.scope?.isVideos == true || (place.subject == nil && active.editor != nil)
    }

    private func sessionsToRead(_ place: AttributeWindowPlace) -> [LogbookEntry] {
        guard place.scope != nil, !readsVideo(place) else { return [] }
        return AttributeSubject.sessionsToRead(for: place.subject, in: model.entries)
    }

    /// Where an edit made now goes; `nil` while there is no level to edit.
    private func level(_ place: AttributeWindowPlace) -> AttributeLevel? {
        place.level(inVideo: active.editor.map(ObjectIdentifier.init))
    }

    /// The video's data file in view: the one chosen, or the first at the wider levels.
    private func videoInput(_ place: AttributeWindowPlace) -> Input? {
        guard let project = active.editor?.project else { return nil }
        return place.scope?.inputID.flatMap { project.input($0) } ?? project.dataInputs.first
    }

    private func videoSession(_ place: AttributeWindowPlace) -> TelemetrySession? {
        videoInput(place).flatMap { active.editor?.sessions[$0.id] }
    }

    private func subtitle(_ place: AttributeWindowPlace) -> String {
        if place.scope?.isVideos == true { return active.editor?.exportBaseName ?? "" }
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
        typing.settle {
            // The car or the session the sidebar names, which is not the one stored when that has gone.
            if let subject = place.subject { storedSubject = subject.storageValue }
            renamesFollowed = model.carRenames.count
            storedScope = scope.storageValue
        }
    }

    /// Applies what a menu command or a button asked the window to show.
    private func takeRequest() {
        guard let request = router.request else { return }
        router.request = nil
        typing.settle {
            if let subject = request.subject {
                storedSubject = subject.storageValue
                renamesFollowed = model.carRenames.count
            }
            if let scope = request.scope { storedScope = scope.storageValue }
            storedTab = request.tab
            if request.focusesWaiting, request.tab == .attributes { focusFirstWaiting = true }
        }
    }
}

// MARK: - The table, and writing it

extension AttributeMappingWindow {
    private func table(_ place: AttributeWindowPlace, _ mappings: LogbookMappings) -> AttributeTable {
        var table = AttributeTable(chain: chain(place, mappings))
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
        table.waiting = editor.channelsWaitingForData(input: place.scope?.inputID).reduce(into: [:]) {
            if mappable.contains($1.identifier) { $0[$1.identifier] = $1 }
        }
        return table
    }

    private func chain(_ place: AttributeWindowPlace, _ mappings: LogbookMappings) -> AttributeMappingChain {
        let scope = place.scope ?? .global
        guard readsVideo(place) else {
            return mappings.chain(
                editing: scope, session: subjectSession(of: place)?.ownMapping ?? AttributeMappingTable(),
                car: place.subject?.car ?? "")
        }
        return AttributeMappingResolver(
            global: model.allSessionsMapping,
            project: active.editor?.project.settings.attributeMappings ?? AttributeMappingTable(),
            input: videoSettings(place)?.attributeMappings ?? AttributeMappingTable()
        ).chain(editing: scope)
    }

    private func videoSettings(_ place: AttributeWindowPlace) -> DataInputSettings? {
        place.scope?.inputID.flatMap { active.editor?.project.input($0) }?.dataSettings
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
        case nil: return ""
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

    /// The level a row was drawn for, and the renames there had been by then.
    private struct Drawn {
        var level: AttributeLevel?
        var renames: Int
    }

    /// Writes one row at the level it was drawn for: a step of the video's Undo at its levels, and of the
    /// mappings' own at the Logbook's. A field may write late, as it loses the keyboard or goes away; when
    /// the window is not on that level any more, what was typed goes nowhere.
    private func write(_ role: ChannelRole, _ mapping: AttributeMapping, in drawn: Drawn) {
        let place = place
        guard let level = level(place),
            drawn.level?.following(model.carRenames.dropFirst(drawn.renames)) == level
        else { return }
        switch level {
        case .video(_, nil):
            active.editor?.edit(LogbookEditName.changingMapping) {
                $0.settings.attributeMappings[role.identifier] = mapping
            }
        case .video(_, let id?):
            guard var new = videoSettings(place) else { return }
            new.attributeMappings[role.identifier] = mapping
            active.editor?.updateInput(id, name: LogbookEditName.changingMapping) { $0.kind = .data(new) }
        case .logbook(let place):
            model.changeMappings([LogbookMappingEdit(at: place, rows: [role.identifier: mapping])])
        }
    }

    // MARK: - A row's menu

    private func actions(
        for role: ChannelRole, at place: AttributeWindowPlace, _ mappings: LogbookMappings,
        chain: AttributeMappingChain
    ) -> AttributeRowActions {
        let drawn = Drawn(level: level(place), renames: model.carRenames.count)
        let targets: [AttributeRowMove.Target] =
            switch place.scope {
            case .session: place.subject?.car == nil ? [.allSessions] : [.car, .allSessions]
            case .car: [.allSessions]
            case .global, .project, .input, nil: []
            }
        let moves = targets.compactMap { target in
            move(role, to: target, at: place, mappings).map {
                AttributeRowMove(target: target, isHeldByCar: $0 == .carSetsItsOwn)
            }
        }
        return AttributeRowActions(
            moves: moves, canClear: !chain.own[role.identifier].isAutomatic,
            // Worked out again once a column half typed in the row has been written.
            move: { target in
                typing.settle {
                    guard case .offered(let edits) = move(role, to: target, at: self.place, model.mappings)
                    else { return }
                    model.changeMappings(edits)
                }
            },
            clear: { typing.settle { write(role, AttributeMapping(), in: drawn) } })
    }

    private func move(
        _ role: ChannelRole, to target: AttributeRowMove.Target, at place: AttributeWindowPlace,
        _ mappings: LogbookMappings
    ) -> LogbookMappings.Move? {
        let car = place.subject?.car ?? ""
        guard case .logbook(let from) = level(place) else { return nil }
        return mappings.move(
            role.identifier, from: from, session: subjectSession(of: place)?.ownMapping ?? AttributeMappingTable(),
            car: car, to: target == .car ? .car(car) : .allSessions)
    }

    /// The row with the keyboard, for Edit ▸ Attribute Row.
    private func focusedRow(_ place: AttributeWindowPlace, _ mappings: LogbookMappings) -> AttributeRowActions? {
        guard tab(place) == .attributes, place.scope != nil else { return nil }
        switch focus {
        case .source(let identifier), .threshold(let identifier):
            return ChannelRole(identifier: identifier).map {
                actions(for: $0, at: place, mappings, chain: chain(place, mappings))
            }
        case nil: return nil
        }
    }

    // MARK: - Undo

    /// Edit ▸ Undo here takes back, at a video's levels, the video's last edit; at the Logbook's, the last
    /// mapping changed at any of them (`LogbookModel.mappingUndo`), and nothing else done in the Logbook,
    /// which is the Logbook window's to undo (#932).
    private func undoTag(_ place: AttributeWindowPlace) -> DocumentWindowTag {
        let isVideos = place.scope?.isVideos == true
        let typing = typing
        return DocumentWindowTag(
            stamp: [isVideos, focus != nil],
            manager: {
                if typing.hasTyping { return nil }
                return isVideos ? ActiveEditor.shared.editor?.undoManager : LogbookModel.shared.mappingUndo.manager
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
