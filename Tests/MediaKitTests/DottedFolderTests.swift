import Foundation
import Testing

@testable import MediaKit

/// What a dropped folder is searched for (#838): a folder whatever its name, a package never.
@Suite("Folders with a dot in their names (#838)")
struct DottedFolderTests {
    /// A folder named with a dot is a folder (#838): `runs.d`, `2026.10.18`, `Autocross 11.13` are
    /// opened at the top and as subfolders; a package — an app, a project — is still left shut.
    @Test func aFolderWithADotInItsNameIsOpenedAndAPackageIsNot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "dotted-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = TrackDayImportTests.fixtures.appending(path: "session.vbo")
        func place(_ path: String) throws {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: url)
        }
        try place("runs.d/a.vbo")
        try place("runs.d/b.vbo")
        try place("Days/2026.10.18/c.vbo")
        try place("Days/Autocross 11.13/d.vbo")
        try place("Days/e.vbo")
        try place("Days/.hidden/x.vbo")
        try place("Days/Old.app/Contents/f.vbo")
        try place("Days/Kept.onboardproj/g.vbo")
        try place("Days/Kept.overlayproj/h.vbo")

        let top = TrackDayImport.files(in: [root.appending(path: "runs.d")]).map(\.lastPathComponent)
        #expect(top == ["a.vbo", "b.vbo"])
        let nested = TrackDayImport.files(in: [root.appending(path: "Days")]).map(\.lastPathComponent)
        #expect(nested == ["c.vbo", "d.vbo", "e.vbo"])
        #expect(TrackDayImport.fileCount(of: [root.appending(path: "Days/2026.10.18")]) == 1)
        // A package dropped by itself is not opened either.
        #expect(TrackDayImport.files(in: [root.appending(path: "Days/Old.app")]).isEmpty)
        #expect(TrackDayImport.files(in: [root.appending(path: "Days/Kept.onboardproj")]).isEmpty)
    }
}
