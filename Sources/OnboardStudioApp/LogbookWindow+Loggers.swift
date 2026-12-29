import ProjectModel
import SwiftUI

/// **Add Logger File…** (#936): another logger's file of a session's drive, chosen from its detail, its right-click menu
/// or the Session menu.
extension LogbookWindow {
    static let addLoggerTitle = "Add Logger File…"

    func addLogger(to entry: LogbookEntry) {
        let urls = OpenPanels.chooseLoggerFiles(for: entry)
        guard !urls.isEmpty else { return }
        Task {
            for url in urls { await model.addLogger(at: url, to: entry.id, undo: undoManager) }
        }
    }

    var loggerSheets: LoggerSheets { LoggerSheets(window: self, loggers: model.loggers) }
}

/// Why a file is not on the session it was chosen for, and the sheet that lines one up by hand. Kept out of the
/// window's body for its length.
struct LoggerSheets: ViewModifier {
    let window: LogbookWindow
    @Bindable var loggers: SessionLoggers

    func body(content: Content) -> some View {
        content.alert(
            loggers.problem?.title ?? "",
            isPresented: Binding(get: { loggers.problem != nil }, set: { if !$0 { loggers.problem = nil } }),
            presenting: loggers.problem
        ) { _ in
            Button("OK") {}
        } message: {
            Text($0.words)
        }
        .sheet(item: $loggers.byHand) { request in
            LoggerByHandSheet(
                request: request, load: { await window.model.readBoth(request) },
                save: { window.model.lineUpLogger(request, as: $0, undo: window.undoManager) })
        }
    }
}
