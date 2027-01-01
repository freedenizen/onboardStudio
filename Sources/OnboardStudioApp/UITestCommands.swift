import AppKit
import ProjectModel
import SwiftUI

/// The Testing menu: every item does what the matching open panel would, with a fixture file.
///
/// A CI runner's screen shows 671 points of a menu and no more: a row past that cannot be clicked, and the test
/// that wanted it fails as if the app had done nothing (#655, #1106). So what most tests use is at the top, and the
/// rest is in a submenu by what it is for. A new row goes in the submenu it belongs to; `testing("…")` finds it in
/// whichever it is, so every title is given once. `Scripts/check-testing-menu.sh` holds every menu to its height
/// and reads this declaration to do it: keep it to `Button("…")`, `Menu("…")` and `Divider()`, one to a line.
struct UITestCommands: Commands {
    @FocusedValue(\.editor) private var focused
    private var editor: EditorModel? { focused ?? UITestSupport.currentEditor }

    var body: some Commands {
        CommandMenu("Testing") {
            Button("Add Fixture Video") { add(video: "test-3s.mp4") }
            Button("Add Second Fixture Video") { add(video: "test-rot180.mp4") }
            Divider()
            Button("Add Fixture Data (RaceRender)") { add(data: "racerender-basic.csv") }
            Button("Add Fixture Data (RaceChrono)") { add(data: "racechrono-v3.csv") }
            Button("Add Fixture Data (Noisy CAN)") { add(data: "racechrono-v3-noisy.csv") }
            Button("Add Fixture Data (Coaching Laps)") { add(data: "coaching-laps.csv") }
            Divider()
            Button("Add Fixture Track Day") {
                guard let folder = UITestSupport.fixtures else { return }
                // Through the project in front, else the Logbook window (#395: there may be none).
                if let editor {
                    editor.trackDayRequest = TrackDayRequest(urls: [folder])
                } else {
                    LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [folder])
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
            Divider()
            // More ways for a picture, or several files at once, to come into a video.
            Menu("Videos and Files") {
                Button("Add Fixture Video Again") { add(video: "test-3s.mp4") }
                Button("Add Fixture Camera") { add(video: "stereo-1s.mp4", asCamera: true) }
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
                // A video and a data file in one drop: one step of Undo with what follows (#867).
                Button("Drop Fixture Video and Data") {
                    editor?.addDroppedFiles(["test-4x3-1s.mp4", "racechrono-v3.csv"].compactMap(UITestSupport.fixture))
                }
                // A folder dragged onto the window, which no test can drag (#466).
                Button("Drop Fixture Folder") {
                    if let folder = UITestSupport.fixtures { editor?.addDroppedFiles([folder]) }
                }
            }
            // Other data files, and a project in another state than a test can bring it to.
            Menu("Data and Projects") {
                Button("Add Fixture Data (Autocross)") { add(data: ".runs/autocross.vbo") }
                Button("Add Fixture Data (Autocross, No Gates)") { add(data: ".runs/autocross-no-gates.vbo") }
                // Laps at a circuit the catalogue knows, which a plan is kept for, with something of its own to say
                // about each corner (#937).
                Button("Add Fixture Data (Laps at a Circuit)") {
                    add(data: ".circuit/coaching-corners-at-circuit.csv")
                }
                // The RaceChrono logger's archive, whose CAN channels have numbers for names (#657).
                Button("Add Fixture Data (RaceChrono Archive)") { add(data: "session.rcz") }
                // A GPS logger and an ECU log on its own clock, long enough to line up (#842).
                Button("Add Fixture Data Pair to Line Up") {
                    add(data: ".line-up/line-up-logger.csv")
                    add(data: ".line-up/line-up-ecu.csv")
                }
                // Another day's drive in place of the first data file, as Relink… puts it: its panel cannot be scripted (#993).
                Button("Relink Data to Another Drive") {
                    guard let editor, let url = UITestSupport.fixture("racechrono-v3.csv"),
                        let data = editor.project.dataInputs.first
                    else { return }
                    editor.relink(data, to: url)
                }
                Button("Set Project Car Miata") { editor?.setDetail("Change Car") { $0.car = "Miata" } }
                // A project saved with an Apple Maps picture behind its Track Map (#919). The picture
                // is an invented one: with `ONBOARD_TEST_MAPS_DIR` named, nothing is asked of Apple.
                Button("Open Fixture Project With a Map Picture") {
                    guard let url = UITestSupport.scratchProject("map-picture.onboardproj") else { return }
                    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
                }
                // The video in front as a version before #933 saved it: its data maps itself.
                Button("Reopen as an Earlier Version Saved It") { UITestSupport.reopenFromEarlierVersion(editor) }
            }
            // Sessions into the Logbook, or what it holds of them changed.
            Menu("Logbook Sessions") {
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
                Button("Add Fixture Second Visit in a GR86") { UITestSupport.addSecondVisit(to: editor, car: "GR86") }
                // A third visit to the coaching fixture's circuit, cut short after two laps: too
                // few flying laps for a spread, so Trends ▸ Consistency has no bar for it (#760).
                Button("Add Fixture Short Visit") { UITestSupport.addShortVisit(to: editor) }
                // Three sessions at a circuit with no line, two of them without laps of their own (#934).
                Button("Add Fixture Day Timed by a Line") { UITestSupport.addDayTimedByALine() }
                // An autocross whose logger recorded no gates, which nothing times yet (#1021).
                Button("Add Fixture Autocross Without Gates to Logbook") { UITestSupport.addAutocrossWithoutGates() }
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
                // A RaceChrono session as a build before #477 entered it: its first lap called partial,
                // and no note of a later reading (#498).
                Button("Add Fixture Session Read Before the Lap Fix") { UITestSupport.addSessionReadBeforeTheLapFix() }
                // The car's grip read from two sessions in like air, so a session's Grip line names
                // the air's range, in the unit chosen (#758).
                Button("Add Second Session in the Car With the Air Noted") { UITestSupport.addSessionWithAirNoted() }
                // Every session as a build before #557 entered it: laps without sectors or speeds.
                Button("Forget Every Session's Sectors") { UITestSupport.forgetSectors() }
            }
            // A day's clips, and how the Logbook's window shows things.
            Menu("Logbook Clips and Display") {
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
                // Settings ▸ Units ▸ Temperature changed while a window is on show (#758). The tests
                // fix the unit with a launch argument, which Settings cannot override; this changes
                // the argument instead, and never the Mac's own setting.
                Button("Show the Air in Fahrenheit") {
                    UITestSupport.setArgument(Preferences.temperatureUnit.key, to: "F")
                }
                // The Logbook's toolbar as its shortcut menu shows it, while the window is open (#809).
                Button("Show Logbook Toolbar as Icon Only") { UITestSupport.showLogbookToolbar(.iconOnly) }
                Button("Show Logbook Toolbar as Icon and Text") { UITestSupport.showLogbookToolbar(.iconAndLabel) }
                Button("Show Logbook Toolbar as Text Only") { UITestSupport.showLogbookToolbar(.labelOnly) }
            }
            Menu("Documentation Screenshots") {
                // The documentation screenshots (`DocumentationScreenshots`): a real project, a chosen
                // moment and one window size, so a rerun frames every picture the same way.
                Button("Open Screenshot Project") {
                    guard let path = ProcessInfo.processInfo.environment["ONBOARD_TEST_SCREENSHOT_PROJECT"] else {
                        return
                    }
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
            Divider()
            // What Save does, to a file of the tests' own in place of the save panel: a saved
            // project is called by its file, whatever it was called before (#481).
            Button("Save Project as Scratch File") { UITestSupport.saveAsScratchFile(editor) }
            Button("Open Fixture Project") {
                guard let url = UITestSupport.scratchProject() else { return }
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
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
