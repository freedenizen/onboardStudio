import AppKit
import MediaKit
import ProjectModel

// MARK: - A session into a project

extension LogbookModel {
    /// A new project with the session's data file, its clips and `template` (#394), showing
    /// `then` once it is open (#396).
    func openAsProject(_ entry: LogbookEntry, template: ProjectTemplate?, then: LogbookOpenRequest.Then? = nil) {
        guard entry.resolveFile() != nil else { return }
        PendingLogbookOpen.shared.request = LogbookOpenRequest(
            entry: entry, clips: clipFiles(of: entry), template: template, then: then)
        NSDocumentController.shared.newDocument(nil)
    }

    /// The clips of the session's day that are its picture, in the order they were recorded.
    func clips(of entry: LogbookEntry) -> [ClipRecord] {
        let clips = days.first { $0.id == entry.trackDayID }?.clips.filter { $0.sessionID == entry.id } ?? []
        return clips.sorted { ($0.recordedAt ?? .distantPast, $0.path) < ($1.recordedAt ?? .distantPast, $1.path) }
    }

    /// The clips whose first file still exists, each with its files that do, chapters after their first.
    func clipFiles(of entry: LogbookEntry) -> [LogbookOpenRequest.Clip] {
        clips(of: entry).compactMap { clip in
            RecordingAsset.files(of: clip).map { LogbookOpenRequest.Clip(record: clip, files: $0) }
        }
    }

    /// The built-in templates and the user's own, as New Video from Template offers them.
    static func templates() -> [ProjectTemplate] {
        ProjectTemplate.builtIn + TemplateLibrary.app.entries().compactMap { try? TemplateLibrary.app.load($0) }
    }

    /// The template the last New Video used (Classic Dash to begin with), `nil` for blank.
    static func lastTemplate() -> ProjectTemplate? {
        let name = UserDefaults.standard.string(forKey: "logbook.projectTemplate") ?? "Classic Dash"
        return templates().first { $0.name == name }
    }
}
