import Foundation

/// One app-wide setting: its key and the value to use when nobody has chosen one.
///
/// The point is that both halves are written **once**. A bare `@AppStorage("key") var x = default`
/// at each use site repeats the default as a separate literal every time, and two of them can
/// disagree without anything noticing.
public struct Preference<Value: PreferenceValue>: Sendable {
    public let key: String
    /// What the value is before anyone has set it. Not a fallback for a bad value: a stored value
    /// of the right type is honoured even when it is one the UI would not offer.
    public let unset: Value

    public init(key: String, unset: Value) {
        self.key = key
        self.unset = unset
    }
}

/// A type that can be stored in `UserDefaults` and told apart from "nothing stored".
///
/// Reading has to distinguish unset from zero. `double(forKey:)` returns `0` for both, which is
/// why the nudge step needed a "treat zero as unset" guard at one of its two read sites and not
/// at the other.
public protocol PreferenceValue: Sendable {
    static func read(from defaults: UserDefaults, key: String) -> Self?
    func write(to defaults: UserDefaults, key: String)
}

extension String: PreferenceValue {
    public static func read(from defaults: UserDefaults, key: String) -> String? { defaults.string(forKey: key) }
    public func write(to defaults: UserDefaults, key: String) { defaults.set(self, forKey: key) }
}

extension Bool: PreferenceValue {
    // An optional Bool is the whole point here: it is how "nobody has chosen" is told apart from
    // "chosen false", which is the distinction this protocol exists for.
    // swiftlint:disable:next discouraged_optional_boolean
    public static func read(from defaults: UserDefaults, key: String) -> Bool? {
        // `object(forKey:)` to tell unset from false; `bool(forKey:)` to read it, because that is
        // what understands the "NO" a launch argument arrives as.
        defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key)
    }
    public func write(to defaults: UserDefaults, key: String) { defaults.set(self, forKey: key) }
}

extension Double: PreferenceValue {
    public static func read(from defaults: UserDefaults, key: String) -> Double? {
        defaults.object(forKey: key) == nil ? nil : defaults.double(forKey: key)
    }
    public func write(to defaults: UserDefaults, key: String) { defaults.set(self, forKey: key) }
}

extension Int: PreferenceValue {
    public static func read(from defaults: UserDefaults, key: String) -> Int? {
        defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key)
    }
    public func write(to defaults: UserDefaults, key: String) { defaults.set(self, forKey: key) }
}

/// Every app-wide setting, declared once.
///
/// Lives in `ProjectModel` rather than the app because two of these are read from other modules —
/// `ffmpegPath` from `MediaKit`, the YouTube credentials from the upload flow — and because the
/// global level of #75's inheritance chain has to sit beside `ProjectSettings` for a project to be
/// able to override it.
public enum Preferences {
    // MARK: - Export

    /// `"project"` means "whatever size this project is set to" rather than a named preset.
    public static let defaultExportPreset = Preference(key: "defaultExportPreset", unset: "project")

    /// App-wide speed unit (#75). `automatic` means "whatever the data was recorded in"; anything
    /// else pins it for every project and object that has not pinned its own.
    public static let speedUnit = Preference(key: "speedUnit", unset: SpeedUnitSetting.automatic.rawValue)

    /// The unit the Logbook reads and takes a temperature in (#651), as a
    /// `TemperatureDisplayUnit` raw value. Empty is the region's.
    public static let temperatureUnit = Preference(key: "temperatureUnit", unset: "")

    /// The unit the Logbook writes a long distance in (#651), as a `DistanceDisplayUnit` raw
    /// value. Empty is the region's.
    public static let distanceUnit = Preference(key: "distanceUnit", unset: "")

    /// The global attribute mapping (#111): where each attribute comes from, what the file's
    /// numbers are in, and what objects show it in. The level a project and then an input deviate
    /// from — set once, applied to every later import.
    ///
    /// Stored as JSON text because `@AppStorage` carries property-list values and a table of rows
    /// is not one. `AttributeMappingTable(json:)` reads it.
    public static let attributeMappings = Preference(key: "attributeMappings", unset: "")

    /// The calculated fields every session of the Logbook has (#935), as JSON text for the same reason.
    /// `DataProcessing.inSettings(_:)` reads them.
    public static let calculatedFields = Preference(key: "calculatedFields", unset: "")

    // MARK: - Maps

    /// The colours every Track Map paints a channel in, lowest to highest (#561), as
    /// `ColorRamp.preferenceText`. Empty is `ColorRamp.standard`.
    public static let mapColorRamp = Preference(key: "mapColorRamp", unset: "")

    // MARK: - Analysis

    /// The Analysis view's panels (#556), as `AnalysisLayout.preferenceText`. Empty is the standard.
    public static let analysisLayout = Preference(key: "analysisLayout", unset: "")

    // MARK: - Setups

    /// The unit tyre pressures are typed and read in on a setup sheet (#559), as a
    /// `SetupUnits.Pressure` raw value. Empty follows the speed: psi with miles an hour, else bar.
    public static let setupPressureUnit = Preference(key: "setupPressureUnit", unset: "")

    // MARK: - Editing

    /// How far one arrow-key press moves the selected object, in pixels of the exported frame.
    public static let nudgeStepPixels = Preference(key: "nudgeStepPixels", unset: 1.0)

    // MARK: - Tools

    /// Empty means search the usual Homebrew locations.
    public static let ffmpegPath = Preference(key: "ffmpegPath", unset: "")

    // MARK: - YouTube

    public static let youTubeClientID = Preference(key: "youtubeClientID", unset: "")
    public static let youTubeClientSecret = Preference(key: "youtubeClientSecret", unset: "")

    // MARK: - First run and the welcome window

    /// The Logbook is the window at launch (#395); off, a blank project opens instead.
    public static let openLogbookAtLaunch = Preference(key: "openLogbookAtLaunch", unset: true)
    /// A data file added to a project is entered in the logbook too (#349).
    public static let logbookAutoAdd = Preference(key: "logbookAutoAdd", unset: true)
    public static let tourSeen = Preference(key: "tourSeen", unset: false)
    public static let showGettingStarted = Preference(key: "showGettingStarted", unset: true)
    /// The Logbook's own tour and checklist (#452), where the app opens.
    public static let logbookTourSeen = Preference(key: "logbookTourSeen", unset: false)
    public static let showLogbookGettingStarted = Preference(key: "showLogbookGettingStarted", unset: true)
    /// Steps of the Logbook's checklist that leave nothing in the logbook to read them from.
    public static let logbookCoached = Preference(key: "logbookCoached", unset: false)
    public static let logbookSawProgress = Preference(key: "logbookSawProgress", unset: false)
    /// A session added to the logbook has its weather looked up (#560): the circuit's place,
    /// rounded to about 10 km, and the date go to Open-Meteo.
    public static let lookUpWeather = Preference(key: "lookUpWeather", unset: true)
    /// When the lookup first ran, as seconds since 1970; 0 before. Sessions added earlier are
    /// offered once rather than looked up unasked.
    public static let weatherSince = Preference(key: "weatherSince", unset: 0.0)
    /// The offer to fill in the earlier sessions has been taken or turned down.
    public static let weatherOfferAnswered = Preference(key: "weatherOfferAnswered", unset: false)
    /// A circuit has its aerial photo fetched when a session there is added or replayed (#918): a box
    /// round the circuit goes to the public mapping agency that has photos there (`AerialPhotoSource`).
    public static let fetchAerialPhotos = Preference(key: "fetchAerialPhotos", unset: true)
    /// When that began, as seconds since 1970; 0 before. The circuits of sessions added earlier are
    /// not all asked about at the first launch: their photo comes with Replay, or by hand.
    public static let aerialSince = Preference(key: "aerialSince", unset: 0.0)
    /// Replay lays the circuit's aerial photo under the road, when there is one.
    public static let replayShowsPhoto = Preference(key: "replayShowsPhoto", unset: true)

    /// All of them, for the test that no two share a key.
    public static let allKeys: [String] = [
        defaultExportPreset.key, speedUnit.key, attributeMappings.key, calculatedFields.key, nudgeStepPixels.key,
        ffmpegPath.key, gpsThresholds.key,
        youTubeClientID.key,
        youTubeClientSecret.key, openLogbookAtLaunch.key, tourSeen.key, showGettingStarted.key,
        logbookTourSeen.key, showLogbookGettingStarted.key, logbookCoached.key, logbookSawProgress.key,
        mapColorRamp.key, analysisLayout.key, setupPressureUnit.key, lookUpWeather.key, weatherSince.key,
        weatherOfferAnswered.key, fetchAerialPhotos.key, aerialSince.key, replayShowsPhoto.key,
    ]
}

extension UserDefaults {
    /// The stored value, or the preference's own `unset` value.
    public func value<Value>(for preference: Preference<Value>) -> Value {
        Value.read(from: self, key: preference.key) ?? preference.unset
    }

    /// Whether anyone has chosen a value, as distinct from it happening to equal the default.
    public func isSet<Value>(_ preference: Preference<Value>) -> Bool {
        object(forKey: preference.key) != nil
    }

    public func set<Value>(_ value: Value, for preference: Preference<Value>) {
        value.write(to: self, key: preference.key)
    }

    /// Back to following the default.
    public func reset<Value>(_ preference: Preference<Value>) {
        removeObject(forKey: preference.key)
    }

    /// `key` given `value` as a launch argument would give it, while the app runs: the UI tests'
    /// stand-in for a change in Settings, which a launch argument outranks (#758). Replacing the
    /// argument domain tells nobody watching the key — `@AppStorage` among them — so the change
    /// is announced as a write of the key would announce it (#833).
    public func setArgument(_ value: String, forKey key: String) {
        var arguments = volatileDomain(forName: UserDefaults.argumentDomain)
        arguments[key] = value
        willChangeValue(forKey: key)
        setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        didChangeValue(forKey: key)
    }
}
