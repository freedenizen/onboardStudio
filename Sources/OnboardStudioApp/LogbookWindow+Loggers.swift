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

    var loggerProblem: LoggerProblemAlert { LoggerProblemAlert(loggers: model.loggers) }
}

/// Why a file is not on the session it was chosen for.
struct LoggerProblemAlert: ViewModifier {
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
    }
}
