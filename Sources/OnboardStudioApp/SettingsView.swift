import ProjectModel
import SwiftUI
import TelemetryKit

/// The Preferences window.
struct SettingsView: View {
    @Environment(UpdaterModel.self) private var updater
    @AppStorage(Preferences.defaultExportPreset.key) private var defaultExportPreset = Preferences
        .defaultExportPreset.unset
    @AppStorage(Preferences.ffmpegPath.key) private var ffmpegPath = Preferences.ffmpegPath.unset
    @AppStorage(Preferences.logbookAutoAdd.key) private var logbookAutoAdd = Preferences.logbookAutoAdd.unset
    @AppStorage(Preferences.lookUpWeather.key) private var lookUpWeather = Preferences.lookUpWeather.unset
    @AppStorage(Preferences.fetchAerialPhotos.key) private var fetchAerialPhotos = Preferences.fetchAerialPhotos.unset
    @AppStorage(Preferences.openLogbookAtLaunch.key) private var openLogbookAtLaunch = Preferences.openLogbookAtLaunch
        .unset
    @AppStorage(Preferences.speedUnit.key) private var speedUnit = Preferences.speedUnit.unset
    @AppStorage(Preferences.temperatureUnit.key) private var temperatureUnit = Preferences.temperatureUnit.unset
    @AppStorage(Preferences.distanceUnit.key) private var distanceUnit = Preferences.distanceUnit.unset
    @AppStorage(Preferences.nudgeStepPixels.key) private var nudgeStep = Preferences.nudgeStepPixels.unset
    @AppStorage(Preferences.youTubeClientID.key) private var youtubeClientID = Preferences.youTubeClientID.unset
    @AppStorage(Preferences.youTubeClientSecret.key) private var youtubeClientSecret = Preferences
        .youTubeClientSecret.unset
    @Environment(YouTubeModel.self) private var youtube

    var body: some View {
        ScrollViewReader { form in
            settings.showsWantedKey(in: form)
        }
        .frame(width: 480, height: 560)
    }

    private var settings: some View {
        Form {
            Section("Export") {
                Picker("Default preset", selection: $defaultExportPreset) {
                    Text("Video size").tag("project")
                    ForEach(ExportSettings.namedPresets, id: \.key) { Text($0.name).tag($0.key) }
                }
            }
            Section("Units") {
                Picker("Speed", selection: $speedUnit) {
                    ForEach(SpeedUnitSetting.allCases, id: \.self) { Text($0.displayName).tag($0.rawValue) }
                }
                .accessibilityIdentifier("settings.speedUnit")
                Text(
                    "Automatic shows speed in the unit the data file recorded it in, or in your region's "
                        + "when the file records metres per second, as RaceChrono's do. The Logbook, "
                        + "Coaching and Replay use your region's. A video, and any single object, can "
                        + "still choose its own."
                )
                .font(.caption).foregroundStyle(.secondary)
                // What Automatic comes to is said in the picker, not left to be guessed (#651).
                Picker("Temperature", selection: $temperatureUnit) {
                    Text("Automatic (\(TemperatureDisplayUnit.regional().symbol))").tag("")
                    ForEach(TemperatureDisplayUnit.allCases, id: \.self) { Text($0.symbol).tag($0.rawValue) }
                }
                .accessibilityIdentifier("settings.temperatureUnit")
                Picker("Distance", selection: $distanceUnit) {
                    Text("Automatic (\(DistanceDisplayUnit.regional().symbol))").tag("")
                    ForEach(DistanceDisplayUnit.allCases, id: \.self) { Text($0.symbol).tag($0.rawValue) }
                }
                .accessibilityIdentifier("settings.distanceUnit")
                Text(
                    "Temperature and distance are the Logbook's: a session's air temperature, the "
                        + "distance a season was driven. Automatic is your region's. Short distances, "
                        + "a braking point or a GPS error, are metres or feet with the speed."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                OpenAttributeWindowButton("Map Attributes…", scope: .global)
            } header: {
                Text("Attributes")
            } footer: {
                Text(
                    "Set once for all sessions and all videos: which column of your files supplies "
                        + "each attribute, the unit its numbers are in, and the unit every object "
                        + "shows it in. A car, a session, a video or a single object can still differ."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            MapColourRampSettings()
            Section("Editing") {
                Picker("Arrow keys move objects by", selection: $nudgeStep) {
                    Text("1 px").tag(1.0)
                    Text("2 px").tag(2.0)
                    Text("5 px").tag(5.0)
                }
                Text(
                    "Pixels of the exported frame, so the step is the same in a 1080p and a 4K "
                        + "video. Hold ⇧ for ten times the step. With nothing selected, the "
                        + "arrows step the playhead; , and . always do."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Section("Tools") {
                TextField("ffmpeg path", text: $ffmpegPath, prompt: Text("auto-detect (Homebrew)"))
                    .fieldUndo()
                Text(
                    "Used to convert MTS, MKV and other containers macOS cannot open. "
                        + "Leave blank to search the usual Homebrew locations."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Section("YouTube") {
                TextField("OAuth client ID", text: $youtubeClientID)
                    .fieldUndo()
                SecureField("OAuth client secret", text: $youtubeClientSecret)
                HStack {
                    Text(youtube.isSignedIn ? "Signed in." : "Not signed in.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Sign Out") { youtube.signOut() }.disabled(!youtube.isSignedIn)
                }
                Text(
                    "Create a Google Cloud OAuth client of type “TVs and Limited Input devices” with the "
                        + "YouTube Data API enabled; see docs/youtube.md."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Section("Logbook") {
                Toggle("Open the Logbook at launch", isOn: $openLogbookAtLaunch)
                Toggle("Enter files and clips in the logbook when they are added to a video", isOn: $logbookAutoAdd)
                Text(
                    "The logbook keeps every session the app reads: where and when, the car, every lap. "
                        + "Window ▸ Logbook."
                )
                .font(.caption).foregroundStyle(.secondary)
                // What the app looks up by itself, the weather (#560) and a circuit's photo (#918): what
                // each sends, said where it is switched.
                Toggle("Look up the weather for sessions added to the logbook", isOn: $lookUpWeather)
                    .accessibilityIdentifier("settings.lookUpWeather")
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        "Fills in a session's weather, surface and air temperature when they are empty. The "
                            + "circuit's position, rounded to about 10 km, and the session's date are sent to "
                            + "Open-Meteo, and nothing about you, the car, the laps or the files."
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    Link(WeatherLookup.credit, destination: WeatherLookup.creditURL)
                }
                .font(.caption).foregroundStyle(.secondary)
                Toggle("Get aerial photos of circuits", isOn: $fetchAerialPhotos)
                    .accessibilityIdentifier("settings.fetchAerialPhotos")
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        "Replay lays the photo under the road. When a session at a circuit in one of the countries "
                            + "below is added or replayed, the area the track takes up, widened by 150 m and "
                            + "rounded outward to about 100 m, is sent to that country's mapping agency; in "
                            + "Germany and Belgium to those of the parts it may be in, one after another until one "
                            + "has the photo. No lap times and no positions along the laps are sent, and nothing about "
                            + "you, the car or the files. The photo is kept on this Mac. Countries that want a "
                            + "key of yours are asked only once you have entered one, below."
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    AerialPhotoSourceList()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            AerialPhotoKeySettings()
            GPSThresholdSettings()
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: automaticUpdates)
                Button("Check Now") { updater.checkForUpdates() }.disabled(!updater.canCheckForUpdates)
            }
        }
        .formStyle(.grouped)
    }

    var automaticUpdates: Binding<Bool> {
        Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.automaticallyChecksForUpdates = $0 })
    }
}
