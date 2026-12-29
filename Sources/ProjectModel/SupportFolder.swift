import Foundation

/// Where the app and the command line keep what is the user's: the Logbook, the tracks, the templates and what is
/// worked out from their videos.
///
/// A test run never gets that folder, whether or not the test names one of its own (#935): a test that laid the editor
/// out read the whole Logbook of whoever ran it, and that wrote to it. It gets an empty folder that is this process's
/// alone. The app under a UI test is the app, and is given its folders by the test.
public enum SupportFolder {
    /// `~/Library/Application Support/OnboardStudio`, or a test run's own folder.
    public static let url = url(isTestRun: isTestRun)

    /// Whether this process runs the package's tests.
    public static let isTestRun = isTestRun(
        executable: Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments.first ?? ""),
        arguments: CommandLine.arguments)

    /// The tests are loaded into a program of the toolchain: SwiftPM's helpers, or `xctest`. The app and `onboard` are
    /// told from them by what runs, not by a setting that a test could forget. A list of the programs that are tests,
    /// rather than of those that are not, so that `onboard` under another name keeps finding the user's Logbook.
    static func isTestRun(executable: URL, arguments: [String]) -> Bool {
        let name = executable.lastPathComponent
        return ["swiftpm-testing-helper", "swiftpm-xctest-helper", "xctest"].contains(name)
            || name.hasSuffix(".xctest") || arguments.dropFirst().contains("--test-bundle-path")
    }

    static func url(isTestRun: Bool) -> URL {
        let files = FileManager.default
        let temporary = URL(fileURLWithPath: NSTemporaryDirectory())
        let base =
            isTestRun
            ? temporary.appending(path: "OnboardStudio-tests-\(UUID().uuidString)/Application Support")
            : files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? temporary
        return base.appending(path: "OnboardStudio")
    }
}
