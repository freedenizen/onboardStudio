import AppKit
import ProjectModel

/// The projects the UI tests open and save, in scratch folders of their own.
extension UITestSupport {
    /// A copy of the fixture project (with the media it references) in a scratch folder, so tests
    /// can save it without touching the checkout. Made once per app launch, reused afterwards —
    /// or, with `ONBOARD_TEST_SCRATCH` named, once for every launch that names it: a test that
    /// quits and opens the same project again (#820).
    static func scratchProject(_ package: String = "slice.onboardproj") -> URL? {
        guard let fixtures else { return nil }
        let environment = ProcessInfo.processInfo.environment
        let name = environment["ONBOARD_TEST_SCRATCH"] ?? String(ProcessInfo.processInfo.processIdentifier)
        let scratch = FileManager.default.temporaryDirectory.appending(
            path: "onboard-uitests-\(name)", directoryHint: .isDirectory)
        let project = scratch.appending(path: package, directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: project.path) { return project }
        do {
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            for name in [package, "test-3s.mp4", "racerender-basic.csv"] {
                let copy = scratch.appending(path: name)
                // The media is there already when another fixture project was opened first.
                guard !FileManager.default.fileExists(atPath: copy.path) else { continue }
                try FileManager.default.copyItem(at: fixtures.appending(path: name), to: copy)
            }
            return project
        } catch {
            return nil
        }
    }

    /// Saves the project in `editor`'s window as "Saved Track Day", in a folder of its own under
    /// the temporary folder, as Save As would.
    static func saveAsScratchFile(_ editor: EditorModel?) {
        guard let window = editor?.window, let document = NSDocumentController.shared.document(for: window),
            let type = document.fileType
        else { return }
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "onboard-uitests-saved-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suffix = document.fileNameExtension(forType: type, saveOperation: .saveAsOperation) ?? "onboardproj"
        let name = "Saved Track Day." + suffix
        document.save(to: folder.appending(path: name), ofType: type, for: .saveAsOperation) { _ in }
    }
}
