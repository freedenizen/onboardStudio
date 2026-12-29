import Foundation
import MediaKit
import ProjectModel
import Testing

@testable import OnboardStudioApp

/// What every suite here calls before it makes a view or a model of the app.
@MainActor
enum AppTestSupport {
    private static let scratch: URL = {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "OnboardStudioAppTests-\(UUID().uuidString)")
        for (name, path) in [
            ("ONBOARD_TEST_LOGBOOK_DIR", "Logbook"), ("ONBOARD_TEST_TRACKS_DIR", "Tracks"),
            ("ONBOARD_TEST_TEMPLATES_DIR", "Templates"),
        ] {
            setenv(name, folder.appending(path: path).path, 1)
        }
        // As the launch argument the UI tests give: for this process alone, and written nowhere. The Logbook is empty,
        // and neither weather nor photos are asked for.
        UserDefaults.standard.setVolatileDomain(
            [
                "uiTesting": true, Preferences.lookUpWeather.key: false, Preferences.showGettingStarted.key: true,
            ], forName: UserDefaults.argumentDomain)
        // As the app does when it starts. Set this once, before any suite's first test, and never to another folder.
        ProjectCompiler.logbookDirectory = UITestSupport.logbookDirectory
        return folder
    }()

    /// Gives this process a Logbook, a track library and templates of its own. An editor reads the whole Logbook when
    /// it has to, and that writes to it: laid out by a test, it did so to the Logbook of whoever ran the test (#935).
    static func isolate() throws {
        let scratch = scratch.path
        try #require(AppLogbook.shared.directory.path.hasPrefix(scratch))
        try #require(ProjectCompiler.logbookDirectory?.path.hasPrefix(scratch) == true)
        try #require(UITestSupport.tracksDirectory?.path.hasPrefix(scratch) == true)
        try #require(UITestSupport.templatesDirectory?.path.hasPrefix(scratch) == true)
    }
}
