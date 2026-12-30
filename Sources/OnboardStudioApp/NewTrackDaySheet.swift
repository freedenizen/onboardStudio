import ProjectModel
import SwiftUI
import TelemetryKit

/// Where a track day begins (#393): the date, the circuit, the car and driver, what the day was
/// like — before a single file exists. Create saves the day and shows it.
struct NewTrackDaySheet: View {
    let knownCars: [String]
    /// The circuit names typed into the logbook before (#455).
    var knownCircuits: [String] = []
    let lastDay: TrackDay?
    /// The circuit to begin with: New Track Day Here… on a circuit's card (#460).
    var circuitKey: String?
    let create: (TrackDay) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var circuit: Circuit?
    @State private var typedName = ""
    @State private var car = ""
    @State private var driver = ""
    @State private var weather: SessionConditions.Weather?
    @State private var track: SessionConditions.Track?
    @State private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Track Day").font(.title2)
            Form {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .accessibilityIdentifier("trackday.new.date")
                LabeledContent("Circuit") { circuitField }
                LabeledContent("Car") {
                    HStack {
                        // The row is labelled already: a second title would be drawn beside it as
                        // "Car · What you drove" (#457). The prompt is the hint inside the field.
                        // Hidden, a title would still be read out beside the field's own name (#1028).
                        TextField("", text: $car, prompt: Text("What you drove"))
                            .fieldUndo()
                            .labelsHidden()
                            .accessibilityLabel("Car")
                            .accessibilityIdentifier("trackday.new.car")
                        if !knownCars.isEmpty {
                            Menu {
                                ForEach(knownCars, id: \.self) { known in Button(known) { car = known } }
                            } label: {
                                Label("Cars in the Logbook", systemImage: "car")
                            }
                            .labelStyle(.iconOnly).fixedSize()
                            .help("A car the logbook already knows")
                        }
                    }
                }
                TextField("Driver", text: $driver)
                    .fieldUndo()
                    .accessibilityIdentifier("trackday.new.driver")
                Picker("Weather", selection: $weather) {
                    Text("Not noted").tag(SessionConditions.Weather?.none)
                    ForEach(SessionConditions.Weather.allCases, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                }
                // "Surface", not "Track": two rows under Circuit, "Track" asked which track (#468).
                Picker("Surface", selection: $track) {
                    Text("Not noted").tag(SessionConditions.Track?.none)
                    ForEach(SessionConditions.Track.allCases, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                }
                TextField("Notes", text: $notes, axis: .vertical)
                    .fieldUndo()
                    .lineLimit(2...4)
                    .accessibilityIdentifier("trackday.new.notes")
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("trackday.new.cancel")
                Button("Create", action: commit).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("trackday.new.create")
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            car = lastDay?.car ?? ""
            driver = lastDay?.driver ?? ""
            if let circuitKey {
                circuit = CircuitCatalog.circuit(id: circuitKey)
                if circuit == nil { typedName = circuitKey }
            }
        }
    }

    /// The circuit chosen, or a search of the catalogue; a name the catalogue lacks is kept as typed.
    private var circuitField: some View {
        CircuitChooser(circuit: $circuit, typedName: $typedName, knownNames: knownCircuits, identifier: "trackday.new")
    }

    private func commit() {
        let day = TrackDay(
            date: date, circuitID: circuit?.id, trackName: circuit == nil && !typedName.isEmpty ? typedName : nil,
            car: car.trimmingCharacters(in: .whitespaces), driver: driver.trimmingCharacters(in: .whitespaces),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            conditions: SessionConditions(weather: weather, track: track))
        create(day)
        dismiss()
    }
}
