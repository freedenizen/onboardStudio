import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// A track day above its sessions (#393): where and when, the car and driver, its conditions
/// and notes, and the ways to fill it. Edits go straight to the day's file, as a session's
/// conditions do — library files, not a document — and each is a step of the Logbook window's
/// Undo (#454).
struct TrackDayHeader: View {
    let day: TrackDay
    /// The day's sessions, newest first, for the clips to be assigned to (#394).
    let sessions: [LogbookEntry]
    let save: (TrackDay) -> Void
    /// The same, with the day's setup noted on its sessions with none as well (#840).
    var saveNotingSetup: ((TrackDay) -> Void)?
    let addSessions: () -> Void
    let remove: () -> Void
    /// The circuit names typed into the logbook before (#455).
    var knownCircuits: [String] = []
    @State private var car = ""
    @State private var driver = ""
    /// The circuit as it is being chosen; the day's until Change is pressed, and the day's again
    /// once something is chosen.
    @State private var circuit: Circuit?
    @State private var typedName = ""
    @State private var showConditions = false
    /// Whether the clips are listed: as the driver last said, and until they say, folded away
    /// when each has its session and listed when one is waiting for one (#681).
    @State private var clipsShown = ClipsShown.automatic
    @FocusState private var focus: Field?
    /// Settings ▸ Units, observed: the conditions' temperature follows a change at once (#758).
    /// Not `private`: the views are built from other files, and the older Swift of the CodeQL scan
    /// counts a private stored property in the memberwise initializer, making it private (#805).
    var units = AppUnits()
    /// The room in the column a day's unfolded clips may take, from heights the list does not
    /// change (#758); `nil` outside the Logbook's column.
    var room: LogbookColumnRoom?
    /// One clip in the unfolded list, its name and pop-up over its camera's times.
    @ScaledMetric(relativeTo: .callout) private var clipRowHeight = 46.0
    /// The clips' own height at the width they have, and where the list begins in the column: neither
    /// moves when the list's height changes.
    @State private var clipListContent = 0.0
    @State private var clipListTop = 0.0

    /// What the table needs for its column headings and three sessions. Its rows are the system's
    /// and do not grow with the text size.
    private static let tableForThreeSessions = 34.0 + 3 * 25.0
    /// The header's padding under the list, and the divider under the header.
    private static let underTheList = 16.0 + 1

    enum Field: Hashable { case car, driver }
    enum ClipsShown { case automatic, open, closed }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.title).font(.title3.weight(.semibold))
                        .accessibilityIdentifier("trackday.header.title")
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                        .accessibilityIdentifier("trackday.header.subtitle")
                }
                Spacer()
                Button("Add Files…", systemImage: "doc.badge.plus", action: addSessions)
                    .help("Enter the day's data files and camera clips, or the folders holding them")
                    .accessibilityIdentifier("trackday.header.addSessions")
                Button("Remove Track Day", systemImage: "trash", role: .destructive, action: remove)
                    .labelStyle(.iconOnly)
                    .help(
                        "Take the day and its sessions out of the logbook; no file is touched, and Edit ▸ Undo "
                            + "brings them back"
                    )
                    .accessibilityIdentifier("trackday.header.remove")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                // The date can be put right after the day exists (#654): a day begun with New
                // Track Day… has whatever date was typed, and there was no way to change it short
                // of removing the day.
                GridRow(alignment: .firstTextBaseline) {
                    Text("Date").foregroundStyle(.secondary)
                    DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .fixedSize()
                        .help(
                            "The day this was driven. Its sessions are counted on this date, "
                                + "and each keeps the date and time its file gave it"
                        )
                        .accessibilityLabel("Date")
                        .accessibilityIdentifier("trackday.header.date")
                }
                GridRow(alignment: .firstTextBaseline) {
                    Text("Circuit").foregroundStyle(.secondary)
                    circuitRow
                }
                GridRow {
                    Text("Car").foregroundStyle(.secondary)
                    TextField("What was driven", text: $car)
                        .focused($focus, equals: .car)
                        .onSubmit(commit)
                        .frame(maxWidth: 240)
                        // Its title is the hint inside it; the word beside it is not its label (#673).
                        .accessibilityLabel("Car")
                        .accessibilityIdentifier("trackday.header.car")
                }
                GridRow {
                    Text("Driver").foregroundStyle(.secondary)
                    TextField("Who drove", text: $driver)
                        .focused($focus, equals: .driver)
                        .onSubmit(commit)
                        .frame(maxWidth: 240)
                        .accessibilityLabel("Driver")
                        .accessibilityIdentifier("trackday.header.driver")
                }
                // A day of runs counts cones (#552); a circuit's day has none to count.
                if sessions.contains(where: \.isRuns) { PenaltyPerConeField(day: day, save: save) }
            }
            .font(.callout)
            DisclosureGroup(isExpanded: $showConditions) {
                ConditionsEditor(day: day, sessions: sessions, save: save, saveNotingSetup: saveNotingSetup)
                    .padding(.top, 4)
            } label: {
                HStack(spacing: 6) {
                    Text("Conditions and Notes").font(.subheadline.weight(.semibold))
                    if !day.conditions.summary.isEmpty {
                        Text(day.conditions.summary(temperature: units.temperature))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            // Its heading opens it as the Clips' under it does (#758).
            .disclosureGroupStyle(HeadingDisclosureStyle(identifier: "trackday.header.conditions"))
            if !day.clips.isEmpty { clipsDisclosure }
            if sessionCount == 0 {
                Text("No sessions yet. Add Files… or drop the day's files here.")
                    .font(.callout).foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackday.header.empty")
            }
        }
        .padding()
        .onAppear(perform: load)
        .onChange(of: day.id) {
            load()
            clipsShown = .automatic
        }
        .onChange(of: day.circuitKey) { loadCircuit() }
        .onChange(of: focus) { old, new in if old != nil, new != old { commit() } }
        // Another day chosen: what was typed goes to this day (#758). The window gives each day a
        // header of its own, so this one still holds the day it shows.
        .onDisappear(perform: commit)
    }

    private var sessionCount: Int { sessions.count }

    /// The day's date, saved as a day (not a time) when another is chosen: one step of Undo,
    /// "Change Date".
    private var dateBinding: Binding<Date> {
        Binding(
            get: { day.date },
            set: { chosen in
                let start = TrackDay.startOfDay(chosen)
                guard start != day.date else { return }
                var changed = day
                changed.date = start
                save(changed)
            })
    }

    /// Where the day was driven, which can be named or corrected after the day exists (#455): a
    /// day made for files from a place the catalogue does not know begins with no circuit, and
    /// its sessions were stuck under a circuit named after each file. The choice goes to the
    /// sessions that had what the day had.
    private var circuitRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            // As wide as Car and Driver under it.
            CircuitChooser(
                circuit: $circuit, typedName: $typedName, knownNames: knownCircuits, identifier: "trackday.header",
                fieldWidth: 240)
            // Change was pressed and nothing chosen yet: the way back, without choosing again.
            if circuit == nil, typedName.isEmpty, !day.circuitKey.isEmpty {
                Button("Keep \(day.title)") { loadCircuit() }.buttonStyle(.link)
                    .accessibilityIdentifier("trackday.header.circuit.keep")
            }
        }
        .onChange(of: circuit) { commitCircuit() }
        .onChange(of: typedName) { commitCircuit() }
    }

    private func loadCircuit() {
        circuit = day.circuitID.flatMap(CircuitCatalog.circuit(id:))
        typedName = circuit == nil ? day.trackName ?? "" : ""
    }

    /// Saves the circuit once one is chosen; while the field is empty the day keeps what it had.
    private func commitCircuit() {
        guard circuit != nil || !typedName.isEmpty else { return }
        var changed = day
        changed.circuitID = circuit?.id
        changed.trackName = circuit == nil ? typedName : nil
        if changed.circuitKey != day.circuitKey { save(changed) }
    }

    /// The clips in one line, to be opened: a day's nine recordings were nine lines above its
    /// sessions, and at the size the Logbook first opens they left three session rows in view
    /// (#681). Open by itself while a clip has no session, which is when the list is needed.
    ///
    /// The whole heading opens it, the word as well as the arrow, as one control (#758). Open, the
    /// list scrolls within itself past a handful of clips: a day's nine pushed the sessions out of
    /// the window.
    private var clipsDisclosure: some View {
        let unassigned = day.clips.filter { $0.sessionID == nil }.count
        return DisclosureGroup(
            isExpanded: Binding(
                get: { clipsShown == .automatic ? unassigned > 0 : clipsShown == .open },
                set: { clipsShown = $0 ? .open : .closed })
        ) {
            // A height worked out, not only a maximum: a scroll view takes whatever height it is
            // offered, and with a maximum alone the table under it took the room and left the list
            // a slot of half a row. The clips are measured at the width the list has, so a line
            // that wraps is measured again, never fixed. While they fit, nothing scrolls.
            ScrollView {
                clipList.padding(.trailing, 12)
                    .onGeometryChange(for: Double.self) {
                        $0.size.height
                    } action: { height in
                        if let moved = LogbookColumnRoom.moved(clipListContent, height) { clipListContent = moved }
                    }
            }
            .frame(height: shownClipListHeight)
            .onGeometryChange(for: Double.self) {
                $0.frame(in: .named(LogbookColumnRoom.space)).minY
            } action: { top in
                if let moved = LogbookColumnRoom.moved(clipListTop, top) { clipListTop = moved }
            }
            .accessibilityIdentifier("trackday.header.clipList")
            .padding(.top, 4)
        } label: {
            HStack(spacing: 6) {
                Text("Clips").font(.subheadline.weight(.semibold))
                Text(Self.clipSummary(count: day.clips.count, unassigned: unassigned))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        // The identifier is on the heading's control: on the group it replaced each clip's own,
        // and the journeys that assign a clip could no longer find it (#681).
        .disclosureGroupStyle(HeadingDisclosureStyle(identifier: "trackday.header.clips"))
    }

    /// The camera's clips, each with the session it goes with — matched by the clocks, or chosen
    /// here.
    private var clipList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(day.clips) { clip in
                // The pop-up whole, at its own width: the time a session began is what tells two
                // apart, and beside the clip's name and its times there was room for "Session 2 ·
                // 1…" (#758). What the camera recorded goes under the name, and gives way first.
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Image(systemName: "video").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(clip.name).lineLimit(1).truncationMode(.middle).help(clip.name)
                        Spacer(minLength: 8)
                        Picker("Session", selection: sessionBinding(for: clip)) {
                            Text("Not assigned").tag(UUID?.none)
                            // Newest first, each with its number on the day, as the table's Session
                            // column has it (#773).
                            let numbers = LogbookEntry.sessionNumbers(in: sessions)
                            ForEach(sessions.sorted { (numbers[$0.id] ?? 0) > (numbers[$1.id] ?? 0) }) { session in
                                Text(Self.sessionLabel(session, number: numbers[session.id]))
                                    .tag(Optional(session.id))
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .help(Self.matchHelp(clip.matchedBy))
                        .accessibilityLabel("Session of \(clip.name)")
                        .accessibilityIdentifier("trackday.clip.\(clip.name)")
                    }
                    let recorded = ClipMatcher.describe(clip)
                    Text(recorded).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                        .help(recorded)
                        .accessibilityIdentifier("trackday.clip.\(clip.name).recorded")
                        // Under the name, past the camera's symbol.
                        .padding(.leading, 24)
                }
                .font(.callout)
            }
        }
    }

    private func sessionBinding(for clip: ClipRecord) -> Binding<UUID?> {
        Binding(
            get: { clip.sessionID },
            set: { chosen in
                guard let index = day.clips.firstIndex(where: { $0.id == clip.id }) else { return }
                // The list stays as it is under the hand that is using it: assigning the last
                // clip would otherwise fold it away the moment it was done.
                if clipsShown == .automatic { clipsShown = .open }
                var changed = day
                changed.clips[index].sessionID = chosen
                changed.clips[index].matchedBy = chosen == nil ? nil : .byHand
                // Where it was lined up with the session it leaves means nothing to the next (#751).
                changed.clips[index].lineUp = nil
                ClipLineUps.shared.forget(clip.id)
                save(changed)
                // Its own clock may not put it in the session chosen: then its video is lined up
                // with the session in the background, as Coaching will show.
                if let chosen, let entry = LogbookModel.shared.entry(id: chosen) {
                    ClipLineUps.shared.lineUpIfNeeded(entry)
                }
            })
    }

    /// "Saturday, 23 August 2026 · 3 sessions".
    private var subtitle: String {
        let when = day.date.formatted(date: .complete, time: .omitted)
        let count = "\(sessionCount) session\(sessionCount == 1 ? "" : "s")"
        return "\(when) · \(count)"
    }

    private func load() {
        car = day.car
        driver = day.driver
        loadCircuit()
    }

    private func commit() {
        var changed = day
        changed.car = car.trimmingCharacters(in: .whitespaces)
        changed.driver = driver.trimmingCharacters(in: .whitespaces)
        if changed != day { save(changed) }
    }
}

// What the header's clips say, outside the type's body.
extension TrackDayHeader {
    /// The unfolded list's height (#758). As tall as its clips, up to four and a half of them, so it
    /// says there is more; but no taller than leaves the table its headings and three sessions,
    /// in the room the column has under the list's top; and never less than two whole clips, where
    /// the table scrolls instead. Every input is a height the list does not change — the column's,
    /// the list's top, what stands between the header and the table and under it, the clips' own —
    /// so a height set here cannot set itself again. A fixed bound pushed the table out of sight on
    /// CI's screen (`b4afcfb`); one worked out from the list's and the table's heights as laid out
    /// depended on itself, and never settled on CI (`612212a`).
    fileprivate var shownClipListHeight: Double {
        let bound = (clipRowHeight * 4.5).rounded()
        let wanted = min(clipListContent > 0 ? clipListContent : bound, bound)
        guard let room, room.hasTable, room.column > 0, clipListTop > 0 else { return wanted }
        let free =
            room.column - clipListTop - Self.underTheList - room.between - room.below - Self.tableForThreeSessions
        return max(min(wanted, (clipRowHeight * 2).rounded()), min(wanted, free.rounded()))
    }

    /// "9 clips, each with its session", "9 clips, 2 not assigned to a session".
    static func clipSummary(count: Int, unassigned: Int) -> String {
        let clips = "\(count) clip\(count == 1 ? "" : "s")"
        if unassigned == 0 { return count == 1 ? "\(clips), with its session" : "\(clips), each with its session" }
        return "\(clips), \(unassigned) not assigned to a session"
    }

    /// How the clip came to go with its session, for the pop-up's help tag: never "by the
    /// camera's clock" for a clip that was not matched by it (#757).
    static func matchHelp(_ match: ClipRecord.Match?) -> String {
        switch match {
        case .clock: "Matched by the camera's clock and the log's"
        case .onlySessionThatDay: "The day's only session; the camera's clock did not place it"
        case .onlySessionWithoutClip:
            "Its clock said another day, so it went with the one session of this day that had no video"
        case .byHand: "The session you gave this clip"
        case nil: "The session this clip goes with"
        }
    }

    /// "Session 2 · 12:04 · 12 laps", numbered by `LogbookEntry.sessionNumbers(in:)`.
    static func sessionLabel(_ session: LogbookEntry, number: Int?) -> String {
        var parts = [number.map { "Session \($0)" } ?? "Session"]
        if let date = session.date { parts.append(date.formatted(date: .omitted, time: .shortened)) }
        parts.append("\(session.completeLapCount) laps")
        return parts.joined(separator: " · ")
    }
}

/// The sidebar's days (#393): newest first, under their year when there is more than one.
struct TrackDaySidebarSection: View {
    let groups: [LogbookFilter.Group]
    let days: [TrackDay]
    /// The years folded open. The window opens the chosen day's (#485): with no state of their
    /// own the years all started shut, and the day being worked on lost its row in the sidebar
    /// the moment a file from another year arrived.
    @Binding var openYears: Set<Int>
    /// Sessions dragged from the table onto a day (#454).
    var moveSessions: ([UUID], TrackDay) -> Void = { _, _ in }
    var remove: (TrackDay) -> Void = { _ in }
    /// The day sessions are being dragged over, drawn as the place they will go.
    @State private var target: UUID?

    var body: some View {
        Section("Track Days") {
            let years = Set(days.map(\.year))
            if years.count > 1 {
                ForEach(years.sorted(by: >), id: \.self) { year in
                    DisclosureGroup(isExpanded: isOpen(year)) {
                        ForEach(groups.filter { yearOf($0) == year }, id: \.scope) { group in row(group) }
                    } label: {
                        // On the label alone: on the group it would name every day inside it.
                        Text(String(year)).accessibilityIdentifier("logbook.year.\(year)")
                    }
                }
            } else {
                ForEach(groups, id: \.scope) { group in row(group) }
            }
        }
    }

    private func yearOf(_ group: LogbookFilter.Group) -> Int? { day(of: group)?.year }

    private func isOpen(_ year: Int) -> Binding<Bool> {
        Binding(
            get: { openYears.contains(year) },
            set: { open in
                if open { openYears.insert(year) } else { openYears.remove(year) }
            })
    }

    /// The date over the circuit. On one line — "Aug 23, 2026 · Sonoma Raceway" — the sidebar cut
    /// the circuit off after a letter or two once the count was beside it, and two days on one
    /// date could not be told apart (#457).
    private func row(_ group: LogbookFilter.Group) -> some View {
        Label {
            if let day = day(of: group) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(day.date.formatted(date: .abbreviated, time: .omitted))
                    Text(day.title).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
            } else {
                Text(group.scope.title)
            }
        } icon: {
            Image(systemName: "calendar.day.timeline.left")
        }
        .badge(group.count).tag(group.scope)
        .help(group.scope.title)
        // One element, read as the day was on one line: "Aug 23, 2026 · Sonoma Raceway".
        .accessibilityElement(children: .combine)
        .accessibilityLabel(group.scope.title)
        .accessibilityIdentifier("logbook.day.\(group.scope.title)")
        .contextMenu {
            if let day = day(of: group) { Button("Remove Track Day") { remove(day) } }
        }
        // Sessions dropped on the day are moved to it (#454).
        .dropDestination(for: LogbookSessionDrag.self) { items, _ in
            guard let day = day(of: group), !items.isEmpty else { return false }
            moveSessions(items.map(\.id), day)
            return true
        } isTargeted: { over in
            let id = day(of: group)?.id
            if over { target = id } else if target == id { target = nil }
        }
        .listRowBackground(
            day(of: group)?.id == target && target != nil
                ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.25)) : nil)
    }

    private func day(of group: LogbookFilter.Group) -> TrackDay? {
        guard case .day(let id, _) = group.scope else { return nil }
        return days.first { $0.id == id }
    }
}
