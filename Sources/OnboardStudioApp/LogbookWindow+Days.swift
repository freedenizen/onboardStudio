import AppKit
import MediaKit
import ProjectModel
import SwiftUI

/// The window's ways into a day (#393): which day is chosen, files onto it, a day begun.
extension LogbookWindow {
    /// The day the sidebar has chosen, if it is one.
    var selectedDay: TrackDay? {
        guard case .day(let id, _) = scope else { return nil }
        return model.days.first { $0.id == id }
    }

    /// Files into the logbook: onto the chosen day, else each onto its own (#393).
    func addFiles() {
        let day = selectedDay
        let urls = OpenPanels.chooseTrackDay(for: day)
        if !urls.isEmpty { model.trackDayRequest = TrackDayRequest(urls: urls, day: day) }
    }

    /// The files of a drop on the window, for the same sheet as Add Files….
    static func urls(from providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier("public.file-url") {
            if let item = try? await provider.loadItem(forTypeIdentifier: "public.file-url"),
                let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil)
            {
                urls.append(url)
            }
        }
        return urls
    }

    func create(_ day: TrackDay) {
        model.edit("New Track Day", undo: undoManager) { logbook in
            try logbook.saveDay(day)
            try logbook.addToGarage(day.car)
        }
        scope = .day(id: day.id, title: day.label)
        view = .sessions
    }

    /// The circuit the trends are of: the one chosen in the sidebar, else the day's, else the only
    /// one there is. "No circuit" is not one (#455): its sessions are not visits to one place.
    var trendsCircuit: (id: String, title: String)? {
        if case .circuit(let id, let title) = scope { return id.isEmpty ? nil : (id, title) }
        if let day = selectedDay, !day.circuitKey.isEmpty { return (day.circuitKey, day.title) }
        let circuits = LogbookFilter.circuits(in: model.entries)
        if circuits.count == 1, case .circuit(let id, let title) = circuits[0].scope, !id.isEmpty { return (id, title) }
        return nil
    }

    /// Above the table when some of its sessions were read before a correction to their laps
    /// (#498): what they are, and a button that reads their files again; and when some are behind their
    /// circuit's line or sectors (#934).
    @ViewBuilder var lapReadingOffer: some View {
        let stale = shown.filter(\.needsLapReading)
        if !stale.isEmpty {
            LapReadingOffer(entries: stale) { model.reload() }
            Divider()
        }
        CircuitTimingOffer(entries: shown)
    }

    /// The days were read again: the chosen day is still the chosen day when its circuit, and so
    /// its label, changed (#455) — the sidebar selects by the label, and lost the row.
    /// Where an import's report sent the window (#459): the circuit chosen in the sidebar and its
    /// Trends, or the Season.
    func showRequestedView() {
        guard let destination = model.requestedView else { return }
        model.requestedView = nil
        switch destination {
        case .trends(let circuit, let title):
            scope = .circuit(id: circuit, title: title)
            view = .trends
        case .sessions(let circuit, let title):
            scope = .circuit(id: circuit, title: title)
            view = .sessions
        case .season:
            view = .season
        }
    }

    func followTheChosenDay() {
        if case .day(let id, let title) = scope {
            if let day = model.days.first(where: { $0.id == id }) {
                if day.label != title { scope = .day(id: id, title: day.label) }
            } else {
                // Taken out — by Undo of New Track Day, say (#454).
                scope = .all
            }
        }
        model.choose(selectedDay)
    }

    // MARK: - A drop (#468)

    /// Shown while files are dragged over the window: that it takes them, and where they will go.
    var dropHighlight: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color.accentColor, lineWidth: 3)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .bottom) {
                Label(
                    selectedDay.map { "Add to \($0.label)" } ?? "Add to the Logbook, each file on its own day",
                    systemImage: "plus.circle.fill"
                )
                .font(.headline)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 24)
            }
            .padding(4)
            .allowsHitTesting(false)
            .accessibilityIdentifier("logbook.dropHighlight")
    }

    // MARK: - Sidebar

    var sidebar: some View {
        List(selection: Binding(get: { scope }, set: { if let new = $0 { scope = new } })) {
            Label("All Sessions", systemImage: "book.closed").tag(LogbookScope.all)
                .accessibilityIdentifier("logbook.scope.all")
            if !model.days.isEmpty {
                TrackDaySidebarSection(
                    groups: LogbookFilter.days(in: model.entries, days: model.days), days: model.days,
                    openYears: Bindable(model).openYears, moveSessions: { move($0, to: $1) },
                    remove: { removeDay($0) })
            }
            let circuits = LogbookFilter.circuits(in: model.entries)
            if !circuits.isEmpty {
                Section("Circuits") {
                    ForEach(circuits, id: \.scope) { group in
                        Label(group.scope.title, systemImage: "flag.checkered").badge(group.count).tag(group.scope)
                            // Every session there, timed or not; Trends and the circuit's card count
                            // the timed ones (#895).
                            .help("\(group.count) session\(group.count == 1 ? "" : "s") here, timed or not")
                    }
                }
            }
            let cars = LogbookFilter.cars(in: model.entries, garage: model.cars)
            if !cars.isEmpty {
                Section("Cars") {
                    ForEach(cars, id: \.scope) { group in
                        Label(group.scope.title, systemImage: "car").badge(group.count).tag(group.scope)
                            .contextMenu { carMenu(group) }
                    }
                }
            }
            let years = LogbookFilter.years(in: model.entries)
            if !years.isEmpty {
                Section("Years") {
                    ForEach(years, id: \.scope) { group in
                        Label(group.scope.title, systemImage: "calendar").badge(group.count).tag(group.scope)
                    }
                }
            }
        }
        .accessibilityIdentifier("logbook.sidebar")
        // Where it ends, in global coordinates, for the tour's first card to sit beside it (#761).
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).maxX
        } action: {
            model.sidebarEdge = $0
        }
    }

    /// A car's right-click menu in the sidebar: the car header's corrections (#490, #454).
    @ViewBuilder private func carMenu(_ group: LogbookFilter.Group) -> some View {
        if case .car(let car) = group.scope, !car.isEmpty {
            Button("Rename…") { renamingCar = CarRename(name: car) }
            Button("Map Attributes…") { AttributeMappingWindow.open(openWindow, car: car) }
            Button("Remove from Garage") { removeCar(car) }
                .disabled(!Garage.summary(of: car, entries: model.entries, days: model.days).isUnused)
        }
    }

    /// A new project laid out with `template` (#395), as File ▸ New from Template does.
    func newProject(from template: ProjectTemplate) {
        PendingTemplate.shared.template = template
        NSDocumentController.shared.newDocument(nil)
    }

    /// A new project from the session (#394), laid out with `template`; the next New Video on a
    /// session uses the same layout, as it does after a choice in the session's own menu.
    func newProject(fromSession entry: LogbookEntry, template: ProjectTemplate?) {
        UserDefaults.standard.set(template?.name ?? "", forKey: "logbook.projectTemplate")
        openAsProject(entry, template: template)
    }

    /// The toolbar's New Video (#395): a blank project, the templates, an existing project, the
    /// Templates window and the sample. With a session selected the project is made from that
    /// session, as the button in its detail makes it, and the menu names the session (#449): the
    /// same two words did two different things a few hundred points apart.
    var newProjectMenu: some View {
        // Where a project starts, now that the Logbook is the window at launch (#395).
        Menu {
            if let entry = shownEntry {
                Section("From \(sessionName(entry))") {
                    Button("Blank Video") { newProject(fromSession: entry, template: nil) }
                    ForEach(LogbookModel.templates(), id: \.name) { template in
                        Button(template.name) { newProject(fromSession: entry, template: template) }
                    }
                }
                Section {
                    Button("New Video Without a Session") { NSDocumentController.shared.newDocument(nil) }
                }
            } else {
                Button("Blank Video") { NSDocumentController.shared.newDocument(nil) }
                Section("From a Template") {
                    ForEach(LogbookModel.templates(), id: \.name) { template in
                        Button(template.name) { newProject(from: template) }
                    }
                }
            }
            Divider()
            Button("Open Video…") { NSDocumentController.shared.openDocument(nil) }
            Button("Templates…") { openWindow(id: TemplatesWindow.windowID) }
            Button("Open the Sample Video") { SampleProject.open() }.disabled(
                !SampleProject.isAvailable)
        } label: {
            Label(toolbarMenu: "New Video", systemImage: "doc.badge.plus")
        }
    }

    /// What the toolbar's New Video will make, for its help tag.
    var newProjectHelp: String {
        shownEntry == nil
            ? "A blank video; the menu offers the templates, an existing video and the sample"
            : "A new video from the selected session, or one without it; the menu also offers an "
                + "existing video and the sample"
    }

    /// "Sonoma Raceway, Aug 23, 2026": a session in the few words a menu has room for.
    private func sessionName(_ entry: LogbookEntry) -> String {
        ProjectNaming.name(title: entry.title, date: entry.date)
    }

    // MARK: - Against another session (#397)

    /// The logbook's other sessions at the entry's circuit: the personal best here — or the next
    /// best, when this session holds it — and the visit before this one first, then the rest by
    /// date. Sessions of one day are told apart by their time (#661).
    func comparisons(for entry: LogbookEntry) -> [(title: String, entry: LogbookEntry)] {
        let candidates = LogbookReferences.sessions(
            at: LogbookFilter.circuitKey(of: entry), in: model.entries, excluding: entry.file.contentHash)
        func phrase(_ other: LogbookEntry) -> String {
            LogbookReferences.phrase(for: other, lap: nil, among: candidates)
        }
        var choices: [(title: String, entry: LogbookEntry)] = []
        if let best = LogbookReferences.best(in: candidates, besides: entry) {
            let label = best.standing == .personalBest ? "Personal Best Here" : "Next Best Here"
            choices.append(("\(label) — \(phrase(best.entry))", best.entry))
        }
        if let last = LogbookReferences.lastVisit(in: candidates, before: entry),
            last.id != choices.first?.entry.id
        {
            choices.append(("Last Visit — \(phrase(last))", last))
        }
        for candidate in candidates where !choices.contains(where: { $0.entry.id == candidate.id }) {
            choices.append((CoachingContent.candidateTitle(candidate, among: candidates), candidate))
        }
        return choices
    }

    /// Coach the session with `other` as the reference: the choice goes on the entry, as the
    /// window would keep it, and the window opens on it.
    func compare(_ entry: LogbookEntry, with other: LogbookEntry) {
        var changed = entry
        var settings = entry.coaching ?? CoachingSettings(dataInputID: InputID(entry.id))
        settings.reference = .logbook(entryID: other.id, lap: nil)
        changed.coaching = settings
        model.save(changed)
        CoachingWindow.open(openWindow, entry: changed)
    }
}
