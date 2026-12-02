import ProjectModel
import SwiftUI
import TelemetryKit

/// Settings ▸ Units as a view sees them (#758): a view that holds one is drawn again the moment
/// any of the units changes, so a figure it shows follows the setting at once. The statics on
/// `LogbookWindow` read the same settings, but only when something else redraws the view: the
/// Grip line of a session's detail kept the old temperature until another session was chosen.
struct AppUnits: DynamicProperty {
    @AppStorage(Preferences.speedUnit.key) private var speedChoice = Preferences.speedUnit.unset
    @AppStorage(Preferences.temperatureUnit.key) private var temperatureChoice = Preferences.temperatureUnit.unset
    @AppStorage(Preferences.distanceUnit.key) private var distanceChoice = Preferences.distanceUnit.unset
    @AppStorage(Preferences.setupPressureUnit.key) private var pressureChoice = Preferences.setupPressureUnit.unset

    /// Settings ▸ Units ▸ Speed; with nothing chosen there, the region's (#464).
    var speedSetting: SpeedUnitSetting { SpeedUnitSetting(rawValue: speedChoice) ?? .automatic }
    var speed: SpeedDisplayUnit { speedSetting.shown() }
    /// Settings ▸ Units ▸ Temperature; with nothing chosen there, the region's (#651).
    var temperature: TemperatureDisplayUnit { .chosen(temperatureChoice) }
    /// Settings ▸ Units ▸ Distance; with nothing chosen there, the region's (#651).
    var distance: DistanceDisplayUnit { .chosen(distanceChoice) }
    /// The units of the sentences read outside a project, which follow the speed.
    var coaching: CoachingUnits { .following(speedSetting) }
    /// A setup sheet's units: metric or imperial with the speed, its pressures as chosen (#559).
    var setup: SetupUnits {
        var units = SetupUnits.following(imperial: coaching.distance == .feet)
        if let pressure = SetupUnits.Pressure(rawValue: pressureChoice) { units.pressure = pressure }
        return units
    }
}
