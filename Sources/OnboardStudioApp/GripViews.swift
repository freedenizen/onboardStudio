import ProjectModel
import SwiftUI
import TelemetryKit

// MARK: - The car's grip (#558)

extension LogbookModel {
    /// The limit `entry` is read against: its car's, in its conditions, as the driver adjusted it.
    /// The air's range in its summary is written in `temperature`: a view showing it passes the unit
    /// it observes, so the line follows Settings ▸ Units at once (#758).
    func gripLimit(
        for entry: LogbookEntry, temperature: TemperatureDisplayUnit = LogbookWindow.temperatureUnit
    ) -> CarGripLimit? {
        CarGrip.limit(
            for: entry, among: entries, adjustment: Garage.car(named: entry.car, in: cars)?.gripAdjustment ?? 1,
            temperature: temperature, gps: .app)
    }

    func setGripAdjustment(_ factor: Double, forCar car: String, undo: UndoManager? = nil) {
        edit("Adjust Grip", undo: undo) { try $0.setGripAdjustment(factor, forCar: car) }
    }

    /// The car's limits on a dry and on a wet surface, for its card.
    func gripLimits(
        ofCar car: String, temperature: TemperatureDisplayUnit = LogbookWindow.temperatureUnit
    ) -> (dry: CarGripLimit?, wet: CarGripLimit?) {
        let adjustment = Garage.car(named: car, in: cars)?.gripAdjustment ?? 1
        func limit(_ surface: SessionConditions.Track) -> CarGripLimit? {
            var probe = LogbookEntry(file: .init(path: "", contentHash: "", byteCount: 0, importerID: ""))
            probe.car = car
            probe.conditions.track = surface
            return CarGrip.limit(
                for: probe, among: entries, adjustment: adjustment, temperature: temperature, gps: .app)
        }
        return (limit(.dry), limit(.wet))
    }
}

/// The Grip row of a session's details (#558): how much of the car's grip its best lap used,
/// what that grip is, and where braking stopped before turning. When the car's best is far beyond
/// what the session reached (#859), `farBelow` says so in place of a share that would mean nothing.
struct GripGridRow: View {
    let use: GripUse
    let limit: CarGripLimit
    var farBelow: String?

    var body: some View {
        GridRow(alignment: .firstTextBaseline) {
            Text("Grip").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(farBelow ?? GripWording.measurements(use)).fixedSize(horizontal: false, vertical: true)
                Text(GripWording.against(limit)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if farBelow == nil, let gaps = GripWording.gaps(use) {
                    Text(gaps).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("logbook.detail.grip")
        }
        .help("The session's best lap, against the most grip the car has shown in conditions like these")
    }
}

/// The Grip row of a session whose positions came too seldom to read grip from (#890): why there
/// is no figure, where the share would be.
struct GripNotReadRow: View {
    let reason: String

    var body: some View {
        GridRow(alignment: .firstTextBaseline) {
            Text("Grip").foregroundStyle(.secondary)
            Text(reason).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("logbook.detail.grip")
        }
        .help("Grip is read only from sessions whose GPS gave positions often enough: see GPS Quality in Settings")
    }
}

/// The Grip row of a car's card (#558): what the car has shown on a dry and a wet surface, and the
/// driver's own scale on it.
struct CarGripRow: View {
    let dry: CarGripLimit?
    let wet: CarGripLimit?
    let adjustment: Double
    let adjust: (Double) -> Void

    var body: some View {
        GridRow(alignment: .firstTextBaseline) {
            // The row's identifier sits on its label: on the stack it would cover the stepper's own.
            Text("Grip").foregroundStyle(.secondary).accessibilityIdentifier("car.header.grip")
            VStack(alignment: .leading, spacing: 4) {
                if let dry { Text("Dry: \(dry.summary)") }
                if let wet { Text("Wet: \(wet.summary)") }
                Stepper(
                    value: Binding(get: { (adjustment * 100).rounded() }, set: { adjust($0 / 100) }), in: 50...200,
                    step: 1
                ) {
                    Text("Adjusted to \(Int((adjustment * 100).rounded()))% of what it has shown")
                        .foregroundStyle(.secondary)
                }
                .help("Raise it when the car has more grip than its sessions have shown; grip use is read against this")
                .accessibilityIdentifier("car.header.gripAdjustment")
            }
        }
    }
}
