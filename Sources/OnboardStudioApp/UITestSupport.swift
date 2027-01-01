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

/// The Testing menu: every item does what the matching open panel would, with a fixture file.
struct UITestCommands: Commands {
    @FocusedValue(\.editor) private var focused
    private var editor: EditorModel? { focused ?? UITestSupport.currentEditor }

    var body: some Commands {
        CommandMenu("Testing") {
            Button("Add Fixture Video") { add(video: "test-3s.mp4") }
            Button("Add Fixture Video Again") { add(video: "test-3s.mp4") }
            Button("Add Second Fixture Video") { add(video: "test-rot180.mp4") }
            Button("Add Fixture Camera") { add(video: "stereo-1s.mp4", asCamera: true) }
            Divider()
            Button("Add Fixture Data (RaceRender)") { add(data: "racerender-basic.csv") }
            Button("Add Fixture Data (RaceChrono)") { add(data: "racechrono-v3.csv") }
            Button("Add Fixture Data (Noisy CAN)") { add(data: "racechrono-v3-noisy.csv") }
            Button("Add Fixture Data (Coaching Laps)") { add(data: "coaching-laps.csv") }
            Button("Add Fixture Data (Autocross)") { add(data: ".runs/autocross.vbo") }
            Button("Add Fixture Data (Autocross, No Gates)") { add(data: ".runs/autocross-no-gates.vbo") }
            // A folder dragged onto the window, which no test can drag (#466).
            Button("Drop Fixture Folder") {
                if let folder = UITestSupport.fixtures { editor?.addDroppedFiles([folder]) }
            }
            Button("Add Fixture Track Day") {
                guard let folder = UITestSupport.fixtures else { return }
                // Through the project in front, else the Logbook window (#395: there may be none).
                if let editor {
                    editor.trackDayRequest = TrackDayRequest(urls: [folder])
                } else {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [folder])
                }
            }
            // An autocross timed in runs by its own gates, into the Logbook on its own (#552).
            Button("Add Fixture Autocross to Logbook") {
                guard let file = UITestSupport.fixture(".runs/autocross.vbo") else { return }
                if let editor {
                    editor.trackDayRequest = TrackDayRequest(urls: [file])
                } else {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [file])
                }
            }
            // Two standing starts on a straight, measured on their own (#553).
            Button("Add Fixture Drag Runs to Logbook") {
                guard let file = UITestSupport.fixture(".performance/drag.vbo") else { return }
                if let editor {
                    editor.trackDayRequest = TrackDayRequest(urls: [file])
                } else {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [file])
                }
            }
            // One session at a circuit the catalogue knows (#549). Not among the files the track day
            // above adds, whose tests count and search the sessions it makes.
            Button("Add Fixture Session at a Circuit") {
                guard let file = UITestSupport.fixture(".circuit/coaching-laps-at-circuit.csv") else { return }
                if let editor {
                    editor.trackDayRequest = TrackDayRequest(urls: [file])
                } else {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [file])
                }
            }
            // Into the day chosen in the Logbook window's sidebar (#393).
            Button("Add Fixture Sessions to Selected Day") {
                guard let folder = UITestSupport.fixtures else { return }
                let model = LogbookModel.shared
                model.trackDayRequest = TrackDayRequest(urls: [folder], day: model.selectedDay)
            }
            // A second visit to the coaching fixture's "circuit": the same file name, one row
            // shorter, so it is another session at the same place (#352).
            Button("Set Project Car Miata") { editor?.setDetail("Change Car") { $0.car = "Miata" } }
            Button("Add Fixture Second Visit in a GR86") { UITestSupport.addSecondVisit(to: editor, car: "GR86") }
            // A RaceChrono session as a build before #477 entered it: its first lap called partial,
            // and no note of a later reading (#498).
            Button("Add Fixture Session Read Before the Lap Fix") { UITestSupport.addSessionReadBeforeTheLapFix() }
            // Every session as a build before #557 entered it: laps without sectors or speeds.
            Button("Forget Every Session's Sectors") { UITestSupport.forgetSectors() }
            Button("Add Fixture Second Visit") {
                guard let fixture = UITestSupport.fixture("coaching-laps.csv"),
                    let text = try? String(contentsOf: fixture, encoding: .utf8)
                else { return }
                let folder = FileManager.default.temporaryDirectory.appending(path: "second-visit-\(UUID().uuidString)")
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let copy = folder.appending(path: "coaching-laps.csv")
                let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
                try? lines.dropLast(2).joined(separator: "\n").write(to: copy, atomically: true, encoding: .utf8)
                // Onto a day at the circuit the first visit is at (#455).
                let day = UITestSupport.secondVisitDay()
                if let editor {
                    editor.trackDayRequest = TrackDayRequest(urls: [copy], day: day)
                } else {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [copy], day: day)
                }
            }
            // This menu is as tall as the 768-point screen of a CI runner allows. One more row at
            // this level puts Open Fixture Project below the fold, where a test's click on it does
            // nothing and the test says only that no window came (#655). So what few tests use,
            // and what is here for a check by hand, goes in this submenu:
            // `testing("More Fixtures", …)` chooses from it.
            Menu("More Fixtures") {
                // A third visit to the coaching fixture's circuit, cut short after two laps: too
                // few flying laps for a spread, so Trends ▸ Consistency has no bar for it (#760).
                Button("Add Fixture Short Visit") { UITestSupport.addShortVisit(to: editor) }
                // Three sessions at a circuit with no line, two of them without laps of their own (#934).
                Button("Add Fixture Day Timed by a Line") { UITestSupport.addDayTimedByALine() }
                // An autocross whose logger recorded no gates, which nothing times yet (#1021).
                Button("Add Fixture Autocross Without Gates to Logbook") {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(
                        urls: [".runs/autocross-no-gates.vbo"].compactMap(UITestSupport.fixture))
                }
                // The session at a circuit, at one in Denmark, whose photos want a key (#942).
                Button("Add Fixture Session at a Danish Circuit") { UITestSupport.addMovedSession(to: .djursland) }
                // And at one nobody has open photos of, for a satellite picture (#942).
                Button("Add Fixture Session With No Open Photo") { UITestSupport.addMovedSession(to: .kirkistown) }
                // A day's files with one of them dated another day, and no day chosen (#655).
                Button("Add Fixture Day With One File Dated Apart") {
                    let names = ["racechrono-v2.csv", "session.vbo", "track.nmea", "racechrono-v3.csv"]
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(
                        urls: names.compactMap(UITestSupport.fixture))
                }
                // The same files added to the day chosen in the sidebar: none is from it (#752).
                Button("Add Fixture Day With One File Dated Apart to Selected Day") {
                    let names = ["racechrono-v2.csv", "session.vbo", "track.nmea", "racechrono-v3.csv"]
                    let model = LogbookModel.shared
                    model.trackDayRequest = TrackDayRequest(
                        urls: names.compactMap(UITestSupport.fixture), day: model.selectedDay)
                }
                // Laps at a circuit the catalogue knows, which a plan is kept for, with something of its own to say
                // about each corner (#937).
                Button("Add Fixture Data (Laps at a Circuit)") {
                    add(data: ".circuit/coaching-corners-at-circuit.csv")
                }
                // The RaceChrono logger's archive, whose CAN channels have numbers for names (#657).
                Button("Add Fixture Data (RaceChrono Archive)") { add(data: "session.rcz") }
                Button("Add Fixture Data (GPX)") { add(data: "track.gpx") }
                // Another day's drive in place of the first data file, as Relink… puts it: its panel cannot be scripted (#993).
                Button("Relink Data to Another Drive") {
                    guard let editor, let url = UITestSupport.fixture("racechrono-v3.csv"),
                        let data = editor.project.dataInputs.first
                    else { return }
                    editor.relink(data, to: url)
                }
                // A GPS logger and an ECU log on its own clock, long enough to line up (#842).
                Button("Add Fixture Data Pair to Line Up") {
                    add(data: ".line-up/line-up-logger.csv")
                    add(data: ".line-up/line-up-ecu.csv")
                }
                // A video and a data file in one drop: one step of Undo with what follows (#867).
                Button("Drop Fixture Video and Data") {
                    editor?.addDroppedFiles(["test-4x3-1s.mp4", "racechrono-v3.csv"].compactMap(UITestSupport.fixture))
                }
                // A camera of another shape than the frame's, cropped to fill it (#705).
                Button("Add Fixture Video (4:3)") { add(video: "test-4x3-1s.mp4") }
                // A video of two files played as one, for the fields under a chapter (#759).
                Button("Add Fixture Video With a Second File") {
                    guard let editor, let second = UITestSupport.fixture("test-rot180.mp4") else { return }
                    add(video: "test-3s.mp4")
                    guard let input = editor.project.videoInputs.last else { return }
                    let clip = VideoClip(source: MediaReference.make(for: second, relativeTo: editor.fileURL))
                    editor.updateInput(input.id, name: "Add Clips") { input in
                        guard case .video(var settings) = input.kind else { return }
                        settings.clips.append(clip)
                        input.kind = .video(settings)
                    }
                }
                Button("Add Fixture Image") {
                    if let url = UITestSupport.fixture("arrow.png") { editor?.addImage(at: url) }
                }
                // The car's grip read from two sessions in like air, so a session's Grip line names
                // the air's range, in the unit chosen (#758).
                Button("Add Second Session in the Car With the Air Noted") { UITestSupport.addSessionWithAirNoted() }
                // Settings ▸ Units ▸ Temperature changed while a window is on show (#758). The tests
                // fix the unit with a launch argument, which Settings cannot override; this changes
                // the argument instead, and never the Mac's own setting.
                // A day of more clips than its list shows unfolded: copies of the selected day's (#758).
                Button("Add Copies of the Day's Clips") { UITestSupport.copyTheDaysClips() }
                // A clip on the logbook's session that nothing lines up with it yet (#929).
                Button("Add Fixture Clip to First Session") { UITestSupport.addClipToFirstSession() }
                Button("Add Fixture Clip Over the Best Lap") { UITestSupport.addClipOverTheBestLap() }
                Button("Add Missing Clip Over the Best Lap") {
                    UITestSupport.addClipOverTheBestLap(missing: .firstFile)
                }
                Button("Add Clip Over the Best Lap With a File Missing") {
                    UITestSupport.addClipOverTheBestLap(missing: .middleFile)
                }
                Button("Put the Missing Clip Back") { UITestSupport.putMissingClipBack() }
                Button("Show the Air in Fahrenheit") {
                    UITestSupport.setArgument(Preferences.temperatureUnit.key, to: "F")
                }
                // A project saved with an Apple Maps picture behind its Track Map (#919). The picture
                // is an invented one: with `ONBOARD_TEST_MAPS_DIR` named, nothing is asked of Apple.
                Button("Open Fixture Project With a Map Picture") {
                    guard let url = UITestSupport.scratchProject("map-picture.onboardproj") else { return }
                    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
                }
                // The video in front as a version before #933 saved it: its data maps itself.
                Button("Reopen as an Earlier Version Saved It") { UITestSupport.reopenFromEarlierVersion(editor) }
                // The Logbook's toolbar as its shortcut menu shows it, while the window is open (#809).
                Button("Show Logbook Toolbar as Icon Only") { UITestSupport.showLogbookToolbar(.iconOnly) }
                Button("Show Logbook Toolbar as Icon and Text") { UITestSupport.showLogbookToolbar(.iconAndLabel) }
                Button("Show Logbook Toolbar as Text Only") { UITestSupport.showLogbookToolbar(.labelOnly) }
            }
            // What Save does, to a file of the tests' own in place of the save panel: a saved
            // project is called by its file, whatever it was called before (#481).
            Button("Save Project as Scratch File") { UITestSupport.saveAsScratchFile(editor) }
            Divider()
            Button("Open Fixture Project") {
                guard let url = UITestSupport.scratchProject() else { return }
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
            }
            // The documentation screenshots (`DocumentationScreenshots`): a real project, a chosen
            // moment and one window size, so a rerun frames every picture the same way.
            Button("Open Screenshot Project") {
                guard let path = ProcessInfo.processInfo.environment["ONBOARD_TEST_SCREENSHOT_PROJECT"] else { return }
                NSDocumentController.shared.openDocument(
                    withContentsOf: URL(fileURLWithPath: path), display: true
                ) { _, _, _ in }
            }
            // The project's own files as a track day (#408): a saved project never enters its
            // sessions on opening, and the Logbook's picture should show a day, not an empty state.
            Button("Enter Screenshot Project in Logbook") {
                guard let editor else { return }
                let urls = editor.project.inputs.map { editor.location.resolve($0.source) }
                LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: urls)
            }
            Button("Seek to Screenshot Time") {
                guard let text = ProcessInfo.processInfo.environment["ONBOARD_TEST_SCREENSHOT_TIME"],
                    let seconds = Double(text)
                else { return }
                editor?.seek(to: seconds)
            }
            Button("Size Window for Screenshots") {
                guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let screen = window.screen else { return }
                let size = CGSize(width: 1440, height: 860)
                let visible = screen.visibleFrame
                window.setFrame(
                    CGRect(
                        x: visible.midX - size.width / 2, y: visible.maxY - size.height, width: size.width,
                        height: size.height),
                    display: true)
            }
        }
    }

    private func add(video name: String, asCamera: Bool = false) {
        guard let url = UITestSupport.fixture(name) else { return }
        editor?.addVideos(at: [url], asCamera: asCamera)
    }

    private func add(data name: String) {
        guard let url = UITestSupport.fixture(name) else { return }
        editor?.addData(at: url)
    }
}
