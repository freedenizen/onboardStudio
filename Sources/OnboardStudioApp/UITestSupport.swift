import AppKit
import Importers
import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Hooks for the XCUITest suite (`UITests/`). Active only when the app is launched with
/// `-uiTesting YES`; they replace the file panels the tests cannot drive with menu items that add
/// the fixture files, and let the export sheet write to a directory without a save panel.
enum UITestSupport {
    /// Launched by a UI test, or run by the package's own tests, which nothing has to tell it (#935): either way
    /// nothing is asked of the network, the keychain or the updater, and none of the user's files are touched.
    static var isActive: Bool { SupportFolder.isTestRun || UserDefaults.standard.bool(forKey: "uiTesting") }

    /// Where the widths of panes are kept: the app's preferences. Under the UI tests a store of
    /// their own, emptied at launch, so a test that drags a divider neither starts from the width
    /// the developer left in the real app nor leaves its own there. `-keepPaneWidths YES` keeps
    /// what the launch before left, for the test that quits and opens the app again.
    static let paneDefaults: UserDefaults = {
        let suite = "com.freedenizen.onboardstudio.uitests.panes"
        guard isActive, let store = UserDefaults(suiteName: suite) else { return .standard }
        if !UserDefaults.standard.bool(forKey: "keepPaneWidths") { store.removePersistentDomain(forName: suite) }
        return store
    }()

    /// `ONBOARD_FIXTURES`: the `Tests/Fixtures` directory.
    static var fixtures: URL? {
        ProcessInfo.processInfo.environment["ONBOARD_FIXTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// `ONBOARD_TEST_EXPORT_DIR`: where the export sheet writes instead of asking.
    static var exportDirectory: URL? {
        ProcessInfo.processInfo.environment["ONBOARD_TEST_EXPORT_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
    }

    /// `ONBOARD_TEST_LOGGER_FILE`: the fixture Add Logger File… takes instead of asking (#936).
    static var loggerFile: URL? { ProcessInfo.processInfo.environment["ONBOARD_TEST_LOGGER_FILE"].flatMap(fixture) }

    /// `ONBOARD_TEST_TEMPLATES_DIR`: a scratch folder for the user's templates, so a test that
    /// saves one never writes into the real Application Support. `nil` outside the UI tests.
    static var templatesDirectory: URL? {
        guard isActive else { return nil }
        return ProcessInfo.processInfo.environment["ONBOARD_TEST_TEMPLATES_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
    }

    /// `ONBOARD_TEST_TRACKS_DIR`: a scratch track library, so a test that plans a session never
    /// writes a plan onto the real circuit, and none of the user's circuits change what a test
    /// sees (#458). `nil` outside the UI tests.
    static var tracksDirectory: URL? {
        guard isActive else { return nil }
        return ProcessInfo.processInfo.environment["ONBOARD_TEST_TRACKS_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
    }

    /// `ONBOARD_TEST_IMPORT_DELAY`: seconds an Add Files waits before it reads, so a test has time
    /// to send its sheet away and see the Logbook say the files are being read (#664).
    static var importDelay: Duration? {
        guard isActive else { return nil }
        return ProcessInfo.processInfo.environment["ONBOARD_TEST_IMPORT_DELAY"].flatMap(Double.init).map {
            .seconds($0)
        }
    }

    /// `ONBOARD_TEST_LOGBOOK_DIR`: a scratch logbook, so a test never writes a track day into
    /// the real one. `nil` outside the UI tests.
    static var logbookDirectory: URL? {
        guard isActive else { return nil }
        return ProcessInfo.processInfo.environment["ONBOARD_TEST_LOGBOOK_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
    }

    static func fixture(_ name: String) -> URL? { fixtures?.appending(path: name) }

    /// Getting Started, in a project and in the Logbook, as on a first launch for every test, and
    /// nothing of the Logbook's checklist remembered (#451, #452). A launch argument cannot do it: it
    /// overrides what the app writes, so Hide could not hide anything under test.
    static func resetGettingStarted() {
        guard isActive else { return }
        for key in [
            Preferences.showGettingStarted.key, Preferences.showLogbookGettingStarted.key,
            Preferences.logbookCoached.key, Preferences.logbookSawProgress.key,
        ] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// Four more clips on the day chosen in the Logbook, copies of its first under other names, not
    /// assigned to a session: more than the unfolded list shows at once (#758).
    @MainActor
    static func copyTheDaysClips() {
        let model = LogbookModel.shared
        guard var day = model.selectedDay.flatMap({ chosen in model.days.first { $0.id == chosen.id } }),
            let first = day.clips.first
        else { return }
        for number in 1...4 {
            var copy = first
            copy.id = UUID()
            let folder = URL(fileURLWithPath: first.path).deletingLastPathComponent()
            copy.path = folder.appending(path: "copy-\(number).mp4").path
            copy.fingerprint = "copy-\(number)-\(copy.id.uuidString)"
            copy.sessionID = nil
            copy.matchedBy = nil
            day.clips.append(copy)
        }
        model.saveDay(day)
    }

    /// Sets a preference given at launch as an argument, which no write to the preferences can
    /// override, to `value`: the setting changed while the app runs, as Settings changes it, with
    /// the views that watch it told (#833).
    static func setArgument(_ key: String, to value: String) {
        UserDefaults.standard.setArgument(value, forKey: key)
    }

    /// A copy of the logbook's first session with its grip read, an hour later, in its car (Test Car
    /// when it names none), with the air noted on both: the car's grip in like air then comes from two sessions, and the Grip line of
    /// either names the air's range (#758).
    @MainActor
    static func addSessionWithAirNoted() {
        let logbook = AppLogbook.shared
        guard var first = logbook.entries().first(where: { $0.grip != nil }) else { return }
        first.conditions.ambientCelsius = 20
        // Both in one car, as the car's grip is the car's.
        if first.car.isEmpty { first.car = "Test Car" }
        var second = first
        second.id = UUID()
        second.file.contentHash = "copy-\(second.id.uuidString)"
        second.date = first.date?.addingTimeInterval(3600)
        second.conditions.ambientCelsius = 22
        try? logbook.save(first)
        try? logbook.save(second)
        LogbookModel.shared.reload()
    }

    /// The coaching fixture one row shorter under its own name, entered straight into the logbook
    /// as `car` — a second visit to the same place in another car (#354).
    @MainActor
    static func addSecondVisit(to editor: EditorModel?, car: String) {
        guard let fixture = fixture("coaching-laps.csv"), let text = try? String(contentsOf: fixture, encoding: .utf8)
        else { return }
        let folder = FileManager.default.temporaryDirectory.appending(path: "second-visit-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "coaching-laps.csv")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        try? lines.dropLast(2).joined(separator: "\n").write(to: copy, atomically: true, encoding: .utf8)
        let day = secondVisitDay()
        Task {
            _ = await TrackDayImport.run([copy], into: AppLogbook.shared, car: car, day: day)
            LogbookModel.shared.reload()
            editor?.statusMessage = "Entered the second visit in the \(car)."
        }
    }

    /// The day a second visit to the coaching fixture's circuit goes on (#455). The fixture's file
    /// names no circuit and its trace lies at none of the catalogue, so two of its sessions are
    /// two visits to one place only once somebody says where that is — which is what this does,
    /// as a driver would: a session of the fixture already in the logbook is named (or keeps the
    /// circuit its day gave it), and the new visit goes on a day at the same circuit — the first
    /// visit's own day when that is at the circuit, else a new one. A new day is dated as the
    /// fixture's file is, so the fixture added to a project afterwards, which has no date of its
    /// own, lands on it and takes its circuit.
    @MainActor
    static func secondVisitDay() -> TrackDay {
        let logbook = AppLogbook.shared
        let visits = logbook.entries().filter {
            URL(fileURLWithPath: $0.file.path).lastPathComponent == "coaching-laps.csv"
        }
        let known = visits.first { !LogbookFilter.circuitKey(of: $0).isEmpty }
        // The first visit is on a day at its circuit already: the second joins it there, as it
        // did when both were filed by their date alone.
        if let known, let day = known.trackDayID.flatMap({ logbook.day(id: $0) }),
            day.circuitKey == LogbookFilter.venueKey(of: known)
        {
            return day
        }
        let name = known?.trackName ?? "Stadium"
        for var visit in visits where known?.circuitID == nil && LogbookFilter.circuitKey(of: visit).isEmpty {
            visit.trackName = name
            try? logbook.save(visit)
        }
        let date = fixture("coaching-laps.csv").flatMap(Logbook.fileDate(at:)) ?? Date()
        let day = TrackDay(
            date: date, circuitID: known?.circuitID, trackName: known?.circuitID == nil ? name : nil)
        try? logbook.saveDay(day)
        LogbookModel.shared.reload()
        return day
    }

    /// Enters the RaceChrono v2 fixture and then puts its entry back to what a build before #477
    /// wrote: the laps of the old reading, and the first lap measurement.
    @MainActor
    static func addSessionReadBeforeTheLapFix() {
        guard let fixture = fixture("racechrono-v2.csv") else { return }
        Task {
            let logbook = AppLogbook.shared
            _ = await TrackDayImport.run([fixture], into: logbook)
            if var entry = logbook.entries().first(where: { $0.file.path == fixture.path }),
                let session = try? FormatDetector.importSession(
                    at: fixture, options: SessionBuilder.Options(legacyFirstLap: true))
            {
                entry.readLaps(of: session)
                entry.lapMeasurement = 1
                try? logbook.save(entry)
            }
            LogbookModel.shared.reload()
        }
    }

    static func forgetSectors() {
        let logbook = AppLogbook.shared
        for var entry in logbook.entries() {
            for index in entry.laps.indices {
                entry.laps[index].sectors = []
                entry.laps[index].topSpeed = nil
                entry.laps[index].minSpeed = nil
            }
            entry.splitsMeasurement = 0
            try? logbook.save(entry)
        }
        LogbookModel.shared.reload()
    }

    /// The editor that appeared last. Headless CI runners do not always give the document window
    /// key status, which leaves `@FocusedValue(\.editor)` empty; the Testing menu falls back to this.
    static weak var currentEditor: EditorModel?

    /// Called when an editor appears under the UI tests: remembers it, brings the app to the
    /// front and keeps its windows inside the screen so every control is hittable.
    static func editorAppeared(_ editor: EditorModel) {
        guard isActive else { return }
        currentEditor = editor
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            guard let screen = NSScreen.main else { return }
            let visible = screen.visibleFrame
            for window in NSApp.windows where window.isVisible && !(window is NSPanel) {
                let frame = fit(window.frame, in: visible)
                if frame != window.frame { window.setFrame(frame, display: true) }
            }
            NSApp.windows.last { $0.isVisible && !($0 is NSPanel) }?.makeKeyAndOrderFront(nil)
        }
    }
}
