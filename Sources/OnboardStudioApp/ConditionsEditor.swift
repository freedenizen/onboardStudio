import AppKit
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Weather, track, temperature, tyres, setup and notes, written to the entry as they are set:
/// pickers and the temperature at once, text when Return is pressed or the field is left (#348).
struct ConditionsEditor: View {
    /// Whose conditions these are, so a change of session or day reloads the fields.
    let identity: UUID
    let conditions: SessionConditions
    let notes: String
    /// The car whose setups the sheet offers (#559).
    let car: String
    /// What the setup sheet is of, for its explanation.
    let subject: String
    let save: (SessionConditions, String) -> Void
    /// A day's sessions with no setup noted, which the day's setup sheet offers to note it on
    /// (#840); none for a session.
    var sessionsWithNoSetup = 0
    /// The same as `save`, with the setup noted on those sessions too; `nil` for a session.
    var saveNotingSetup: ((SessionConditions, String) -> Void)?
    @State private var editingSetup = false
    @Environment(\.undoManager) private var undoManager
    @State private var temperature = ""
    /// Settings ▸ Units ▸ Temperature (#651); empty is the region's.
    @AppStorage(Preferences.temperatureUnit.key) private var temperatureChoice = Preferences.temperatureUnit.unset
    private var temperatureUnit: TemperatureDisplayUnit { .chosen(temperatureChoice) }
    @State private var tyres = ""
    @State private var setup = ""
    @State private var notesText = ""
    @FocusState private var focus: Field?

    enum Field: Hashable { case temperature, tyres, setup, notes }

    /// A session's conditions and notes (#348).
    init(entry: LogbookEntry, save: @escaping (LogbookEntry) -> Void) {
        identity = entry.id
        conditions = entry.conditions
        notes = entry.notes
        car = entry.car
        subject = "The setup for this session"
        self.save = { conditions, notes in
            var changed = entry
            // A looked-up field the driver changes is theirs (#560).
            changed.conditions = conditions.keepingLookups(from: entry.conditions)
            changed.notes = notes
            save(changed)
        }
    }

    /// A track day's conditions and notes (#393): the default for the sessions added to it. Its
    /// setup sheet offers to note the setup on `sessions` that have none as well (#840).
    init(
        day: TrackDay, sessions: [LogbookEntry] = [], save: @escaping (TrackDay) -> Void,
        saveNotingSetup: ((TrackDay) -> Void)? = nil
    ) {
        identity = day.id
        conditions = day.conditions
        notes = day.notes
        car = day.car
        subject = "The day's setup, which a session added to the day starts with"
        let changed = { (conditions: SessionConditions, notes: String) -> TrackDay in
            var changed = day
            changed.conditions = conditions
            changed.notes = notes
            return changed
        }
        self.save = { save(changed($0, $1)) }
        if let saveNotingSetup {
            sessionsWithNoSetup = Logbook.sessionsWithNoSetup(on: day, in: sessions).count
            self.saveNotingSetup = { saveNotingSetup(changed($0, $1)) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Conditions").font(.subheadline.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text("Weather").foregroundStyle(.secondary)
                    Picker("Weather", selection: binding(\.weather)) {
                        Text("Not noted").tag(SessionConditions.Weather?.none)
                        ForEach(SessionConditions.Weather.allCases, id: \.self) {
                            Text($0.displayName).tag(Optional($0))
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("logbook.weather")
                }
                GridRow {
                    Text("Surface").foregroundStyle(.secondary)
                    Picker("Surface", selection: binding(\.track)) {
                        Text("Not noted").tag(SessionConditions.Track?.none)
                        ForEach(SessionConditions.Track.allCases, id: \.self) {
                            Text($0.displayName).tag(Optional($0))
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("logbook.track")
                }
                GridRow {
                    Text("Air").foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        TextField(temperatureUnit.symbol, text: $temperature).frame(width: 56)
                            .focused($focus, equals: .temperature)
                            .onSubmit(commit)
                            .accessibilityLabel("Air temperature")
                            .accessibilityIdentifier("logbook.temperature")
                        Text(temperatureUnit.symbol).foregroundStyle(.secondary)
                            .accessibilityIdentifier("logbook.temperature.unit")
                    }
                }
                GridRow {
                    Text("Tyres").foregroundStyle(.secondary)
                    // What each field is, said by the field: its title is only the hint inside it (#1030).
                    TextField("Compound, age, pressures", text: $tyres)
                        .focused($focus, equals: .tyres)
                        .onSubmit(commit)
                        .accessibilityLabel("Tyres")
                        .accessibilityIdentifier("logbook.tyres")
                }
                GridRow {
                    Text("Setup").foregroundStyle(.secondary)
                    setupSummary
                }
                GridRow {
                    Text("Changes").foregroundStyle(.secondary)
                    TextField("What was changed", text: $setup, axis: .vertical).lineLimit(1...3)
                        .focused($focus, equals: .setup)
                        .onSubmit(commit)
                        .accessibilityLabel("Changes")
                        .accessibilityIdentifier("logbook.setup")
                }
            }
            .font(.callout)
            if !conditions.lookedUp.isEmpty { weatherCredit }
            Text("Notes").font(.subheadline.weight(.semibold)).padding(.top, 4)
            TextField("Anything worth remembering about the day", text: $notesText, axis: .vertical).lineLimit(2...6)
                .focused($focus, equals: .notes)
                .onSubmit(commit)
                .accessibilityLabel("Notes")
                .accessibilityIdentifier("logbook.notes")
        }
        .onAppear(perform: load)
        .onChange(of: identity) { load() }
        // The sheet's Tyres line is this one.
        .onChange(of: conditions.tyres) { if focus != .tyres { tyres = conditions.tyres } }
        // The air looked up while the session is on show (#560): leaving the box must not write
        // the empty text back over it.
        .onChange(of: conditions.ambientCelsius) {
            if focus != .temperature { temperature = shown(conditions.ambientCelsius) }
        }
        // The unit changed in Settings while the session is on show (#651).
        .onChange(of: temperatureChoice) {
            if focus != .temperature { temperature = shown(conditions.ambientCelsius) }
        }
        .sheet(isPresented: $editingSetup) {
            SetupSheetEditor(
                subject: subject, car: car, conditions: conditions,
                sessionsWithNoSetup: saveNotingSetup == nil ? 0 : sessionsWithNoSetup, undoManager: undoManager
            ) { conditions, noteOnSessions in
                if noteOnSessions, let saveNotingSetup {
                    saveNotingSetup(conditions, notes)
                } else {
                    save(conditions, notes)
                }
            }
        }
        .onChange(of: focus) { old, new in if old != nil, new != old { commit() } }
        // Another session or day chosen, or the list folded: what was typed goes to the one it
        // was typed for (#758).
        .onDisappear(perform: commit)
    }

    /// Which fields came from the weather record, and whose record it is (#560).
    private var weatherCredit: some View {
        let names = [
            conditions.lookedUp.contains(.weather) ? "Weather" : nil,
            conditions.lookedUp.contains(.track) ? "surface" : nil,
            conditions.lookedUp.contains(.air) ? "air" : nil,
        ]
        .compactMap { $0 }
        let listed = ListFormatter.localizedString(byJoining: names)
        return VStack(alignment: .leading, spacing: 2) {
            Text(
                "\(listed.prefix(1).uppercased() + listed.dropFirst()) from the weather where and when it was "
                    + "driven; change any to note your own."
            )
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("logbook.weatherLookedUp")
            Link(WeatherLookup.credit, destination: WeatherLookup.creditURL)
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    /// What the sheet notes, and the way to it.
    private var setupSummary: some View {
        HStack(spacing: 8) {
            let summary = conditions.sheet.summary(units: .app)
            Text(summary.isEmpty ? "Not noted" : summary)
                .foregroundStyle(summary.isEmpty ? .tertiary : .secondary)
                .lineLimit(1).truncationMode(.tail)
                .accessibilityIdentifier("logbook.setupSummary")
            Button("Edit Setup…") { editingSetup = true }
                .help("Pressures, alignment, dampers, bars and wing, and the setups kept with the car")
                .accessibilityIdentifier("logbook.editSetup")
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<SessionConditions, Value>) -> Binding<Value> {
        Binding(
            get: { conditions[keyPath: keyPath] },
            set: { value in
                var changed = conditions
                changed[keyPath: keyPath] = value
                save(changed, notes)
            })
    }

    private func load() {
        temperature = shown(conditions.ambientCelsius)
        tyres = conditions.tyres
        setup = conditions.setup
        notesText = notes
    }

    /// The text fields into the entry, when any of them changed.
    private func commit() {
        var changed = conditions
        let trimmed = temperature.trimmingCharacters(in: .whitespaces)
        // Only what was typed is read back: a temperature shown to a tenth of a degree Fahrenheit
        // is not the Celsius it came from, and rewriting it would call a looked-up reading typed.
        if trimmed != shown(conditions.ambientCelsius) {
            changed.ambientCelsius = trimmed.isEmpty ? nil : temperatureUnit.celsius(fromField: trimmed)
        }
        changed.tyres = tyres.trimmingCharacters(in: .whitespaces)
        changed.setup = setup.trimmingCharacters(in: .whitespacesAndNewlines)
        let changedNotes = notesText.trimmingCharacters(in: .whitespacesAndNewlines)
        if changed != conditions || changedNotes != notes { save(changed, changedNotes) }
    }

    /// The field's text for a stored temperature, in the unit chosen; empty for none.
    private func shown(_ celsius: Double?) -> String {
        celsius.map { temperatureUnit.fieldText(celsius: $0) } ?? ""
    }
}
