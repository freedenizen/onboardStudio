import Foundation
import Testing

@testable import ProjectModel

/// A test run never has the user's folder (#935).
@Suite("The folder of what is the user's") struct SupportFolderTests {
    private static let real = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    @Test func thisTestRunHasAFolderOfItsOwn() {
        #expect(SupportFolder.isTestRun)
        #expect(!SupportFolder.url.path.hasPrefix(Self.real.path))
        #expect(SupportFolder.url == SupportFolder.url)
        let own = SupportFolder.url.path
        #expect(Logbook().directory.path == own + "/Logbook")
        #expect(TrackLibrary().directory.path == own + "/Tracks")
        #expect(TemplateLibrary().directory.path == own + "/Templates")
    }

    /// As SwiftPM and Xcode run tests.
    @Test(arguments: [
        ("/T/usr/libexec/swift/pm/swiftpm-testing-helper", ["--test-bundle-path", "/b/MediaKitTests.xctest/x"]),
        ("/T/usr/libexec/swift/pm/swiftpm-xctest-helper", ["/b/MediaKitTests.xctest", "/tmp/list"]),
        ("/T/usr/bin/xctest", ["/b/PackageTests.xctest"]),
        ("/T/another-helper", ["--test-bundle-path", "/b/PackageTests.xctest/x"]),
        ("/b/PackageTests.xctest", []),
    ]) func aTestRunIsToldByWhatRunsIt(program: String, arguments: [String]) {
        #expect(SupportFolder.isTestRun(executable: URL(fileURLWithPath: program), arguments: [program] + arguments))
    }

    /// The app, also as a UI test starts it, a copy of it under another name, and the command line, whatever it is given.
    @Test(arguments: [
        ("/Applications/OnboardStudio.app/Contents/MacOS/OnboardStudio", []),
        ("/d/OnboardStudio.app/Contents/MacOS/OnboardStudio", ["-uiTesting", "YES"]),
        ("/d/Review.app/Contents/MacOS/OnboardStudio", []),
        ("/usr/local/bin/onboard", ["probe", "/b/session.xctest"]),
        ("/usr/local/bin/ob", ["logbook", "list"]),
    ]) func theAppAndTheCommandLineHaveTheUsersFolder(program: String, arguments: [String]) {
        #expect(!SupportFolder.isTestRun(executable: URL(fileURLWithPath: program), arguments: [program] + arguments))
    }

    @Test func otherwiseItIsApplicationSupport() {
        #expect(SupportFolder.url(isTestRun: false).path == Self.real.path + "/OnboardStudio")
        #expect(SupportFolder.url(isTestRun: true) != SupportFolder.url(isTestRun: true))
    }
}
