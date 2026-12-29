import AppKit
import ProjectModel
import UniformTypeIdentifiers

enum OpenPanels {
    static func chooseVideo(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .avi, .mpeg2TransportStream, .data]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Several video files at once.
    static func chooseVideos(
        title: String = "Add Files", message: String = "Choose the files to play after the clip's own, in order."
    ) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie, .avi, .mpeg2TransportStream, .data]
        panel.allowsMultipleSelection = true
        return panel.runModal() == .OK ? panel.urls.sorted { $0.lastPathComponent < $1.lastPathComponent } : []
    }

    /// A folder of logbook entries to read in (#350).
    static func chooseLogbookFolder() -> URL? {
        if let directory = UITestSupport.exportDirectory { return directory }
        let panel = NSOpenPanel()
        panel.title = "Import Logbook Export"
        panel.message = "Choose a folder of sessions exported from a logbook."
        panel.prompt = "Import"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Files and folders of a track day for the logbook (#346).
    /// The day's files and folders; with `day`, into that day (#393).
    static func chooseTrackDay(for day: TrackDay? = nil) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = day.map { "Add Sessions to \($0.label)" } ?? "Add Files to Logbook"
        // The logbook's own words for them (#665): "telemetry" is said nowhere else a user reads,
        // and the button adds, it does not open.
        panel.message =
            "Choose the day's files — the logger's data files and the camera's clips — or the folders holding them."
        panel.prompt = "Add"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        // Where files were last added from, not where the last panel of any kind was: after an
        // export that was the folder of the exported videos (#468).
        let lastFolder = UserDefaults.standard.string(forKey: addFilesFolderKey)
        if let lastFolder, FileManager.default.fileExists(atPath: lastFolder) {
            panel.directoryURL = URL(fileURLWithPath: lastFolder, isDirectory: true)
        }
        guard panel.runModal() == .OK else { return [] }
        if let folder = panel.directoryURL { UserDefaults.standard.set(folder.path, forKey: addFilesFolderKey) }
        return panel.urls
    }

    private static let addFilesFolderKey = "logbook.addFilesFolder"

    /// Other loggers' files of a session's drive (#936), beside its own file to begin with. Under UI tests, the one
    /// the test names.
    static func chooseLoggerFiles(for entry: LogbookEntry) -> [URL] {
        if let file = UITestSupport.loggerFile { return [file] }
        let panel = NSOpenPanel()
        panel.title = "Add Logger File"
        panel.message = "Choose the file another logger recorded of this drive: an ECU’s or a CAN logger’s log."
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.directoryURL = entry.resolveFile()?.deletingLastPathComponent()
        return panel.runModal() == .OK ? panel.urls : []
    }

    static func chooseImage() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Add Image"
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .gif, .bmp]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseData() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Add Data File"
        panel.allowedContentTypes = [
            .commaSeparatedText, .plainText, .xml, UTType(filenameExtension: "gpx") ?? .xml, .data,
        ]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static let styleType = UTType(exportedAs: "com.freedenizen.onboardstudio.style", conformingTo: .json)
    /// Styles exported under the app's former name, OverlayGen.
    static let legacyStyleType = UTType(importedAs: ObjectStyle.legacyPasteboardType, conformingTo: .json)

    static func chooseStyle() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Import Object Style"
        panel.allowedContentTypes = [styleType, legacyStyleType, .json]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseStyleDestination(suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Object Style"
        panel.allowedContentTypes = [styleType]
        panel.nameFieldStringValue = suggestedName + "." + ObjectStyle.fileExtension
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// A track definition: one circuit's start/finish line, sectors and corner names.
    ///
    /// Worth its own file type because no licence can give us sector geometry, so a definition one
    /// driver works out and hands to another is the only route there is to a shared library.
    static let trackType = UTType(exportedAs: "com.freedenizen.onboardstudio.track", conformingTo: .json)

    /// Under UI tests, the one written last into `ONBOARD_TEST_EXPORT_DIR`.
    static func chooseTrack() -> URL? {
        if let directory = UITestSupport.exportDirectory { return newestTrack(in: directory) }
        let panel = NSOpenPanel()
        panel.title = "Import Track Definition"
        panel.allowedContentTypes = [trackType, .json]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func newestTrack(in directory: URL) -> URL? {
        func written(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return files?.filter { $0.pathExtension == TrackLibrary.fileExtension }.max { written($0) < written($1) }
    }

    static func chooseTrackDestination(suggestedName: String) -> URL? {
        if let directory = UITestSupport.exportDirectory {
            return directory.appending(path: suggestedName).appendingPathExtension(TrackLibrary.fileExtension)
        }
        let panel = NSSavePanel()
        panel.title = "Export Track Definition"
        panel.allowedContentTypes = [trackType]
        panel.nameFieldStringValue = suggestedName + "." + TrackLibrary.fileExtension
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    static let templateType = UTType(exportedAs: "com.freedenizen.onboardstudio.template", conformingTo: .json)
    /// Templates exported under the app's former name, OverlayGen.
    static let legacyTemplateType = UTType(
        importedAs: "com.freedenizen.overlaygen.template", conformingTo: .json)

    static func chooseTemplate(title: String = "Import Template") -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = [templateType, legacyTemplateType, .json]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Where to export one of the user's templates for sharing.
    static func chooseTemplateDestination(suggestedName: String) -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Template"
        panel.allowedContentTypes = [templateType]
        panel.nameFieldStringValue = suggestedName + "." + ProjectTemplate.fileExtension
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Asks for a marker's name; returns nil when cancelled.
    static func askMarkerName(default name: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Name Marker"
        alert.informativeText = "Markers you cannot tell apart are markers you lose."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = name
        // Nothing beside it names it: the alert's own words are not the field's (#1030).
        field.setAccessibilityLabel("Marker Name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    /// The folder an every-lap export writes its files into (#150).
    static func chooseExportFolder(
        title: String = "Export Every Lap", message: String = "Each lap is written here as its own file."
    ) -> URL? {
        if let directory = UITestSupport.exportDirectory { return directory }
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "Export Here"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// A save panel for a document the app writes — a PDF, a Markdown file — skipped under UI
    /// tests, which write into `ONBOARD_TEST_EXPORT_DIR`.
    static func chooseDocumentDestination(title: String, suggestedName: String, type: UTType, fileExtension: String)
        -> URL?
    {
        if let directory = UITestSupport.exportDirectory {
            return directory.appending(path: suggestedName).appendingPathExtension(fileExtension)
        }
        let panel = NSSavePanel()
        panel.title = title
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = suggestedName + "." + fileExtension
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseExportDestination(suggestedName: String, fileExtension: String = "mp4") -> URL? {
        if let directory = UITestSupport.exportDirectory {
            // The suggested name usually carries the extension already, as the save panel expects.
            let url = directory.appending(path: suggestedName)
            return url.pathExtension == fileExtension ? url : url.appendingPathExtension(fileExtension)
        }
        let panel = NSSavePanel()
        panel.title = "Export Video"
        panel.allowedContentTypes = [fileExtension == "mov" ? .quickTimeMovie : .mpeg4Movie]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}
