import Foundation
import MediaKit
import ProjectModel
import Testing

@testable import OnboardStudioApp

/// What every suite here calls before it makes a view or a model of the app.
@MainActor
enum AppTestSupport {
    /// Stops the test unless the app's folders are the test run's own. It sets nothing: `SupportFolder` sees to that by
    /// itself, for every test target. An editor reads the whole Logbook when it has to, and that writes to it (#935).
    static func requireOwnFolders() throws {
        try #require(SupportFolder.isTestRun && UITestSupport.isActive)
        let own = SupportFolder.url.path
        for real in FileManager.default.urls(for: .applicationSupportDirectory, in: .allDomainsMask) {
            try #require(!own.hasPrefix(real.path))
        }
        for folder in [
            AppLogbook.shared.directory, Logbook(directory: ProjectCompiler.effectiveLogbookDirectory).directory,
            TrackLibrary.app.directory, TemplateLibrary.app.directory, AerialPhotoStore.app.directory,
        ] {
            try #require(folder.path.hasPrefix(own), "\(folder.path)")
        }
    }
}

enum MainThread {
    /// Keeps it longer than the half second after which the app says what takes long, as a slow Mac does: what comes due
    /// meanwhile runs after, in the order it came due.
    @MainActor static func keepBusy() { usleep(1_500_000) }
}
