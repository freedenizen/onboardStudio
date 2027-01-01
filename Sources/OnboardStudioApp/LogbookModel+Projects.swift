import AppKit
import MediaKit
import ProjectModel

// MARK: - A session into a project

extension LogbookModel {
    /// A new project with the session's data file, its clips and `template` (#394), showing
    /// `then` once it is open (#396).
    func openAsProject(_ entry: LogbookEntry, template: ProjectTemplate?, then: LogbookOpenRequest.Then? = nil) {
        guard entry.resolveFile() != nil else { return }
        Task {
            let request = await openRequest(for: entry, template: template, then: then)
            PendingLogbookOpen.shared.add(request)
            NSDocumentController.shared.newDocument(nil)
        }
    }

    /// The session with its clips: each that is there, with its files that are, and words for what is not (#1089).
    func openRequest(
        for entry: LogbookEntry, template: ProjectTemplate?, then: LogbookOpenRequest.Then? = nil
    ) async -> LogbookOpenRequest {
        var request = LogbookOpenRequest(entry: entry, template: template, then: then)
        for clip in clips(of: entry) {
            guard let recording = await RecordingAsset.placed(clip) else {
                let name = URL(fileURLWithPath: clip.path).lastPathComponent
                request.leftOut.append(LeftOutFiles.wholeRecording(name, files: clip.chapterPaths.count + 1))
                continue
            }
            request.clips.append(LogbookOpenRequest.Clip(record: clip, recording: recording))
            if let words = recording.leftOut?.words { request.leftOut.append(words) }
        }
        return request
    }

    /// The clips of the session's day that are its picture, in the order they were recorded.
    func clips(of entry: LogbookEntry) -> [ClipRecord] {
        let clips = days.first { $0.id == entry.trackDayID }?.clips.filter { $0.sessionID == entry.id } ?? []
        return clips.sorted { ($0.recordedAt ?? .distantPast, $0.path) < ($1.recordedAt ?? .distantPast, $1.path) }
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
