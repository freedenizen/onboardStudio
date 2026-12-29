import ProjectModel
import SwiftUI

/// The session whose start/finish and sectors a video asked to be shown in the Logbook (#934), which its window takes
/// from here, open already or not.
@MainActor @Observable final class RequestedTiming {
    static let shared = RequestedTiming()
    var session: UUID?
}

/// **Edit in Logbook…**: the session's **Start/Finish and Sectors…**, where a video that has its laps from the Logbook
/// has them changed.
struct EditTimingInLogbookButton: View {
    let session: UUID
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Edit in Logbook…") {
            RequestedTiming.shared.session = session
            openWindow(id: LogbookWindow.windowID)
        }
        .help("Change what times this session's laps, and how its circuit is split into sectors")
        .accessibilityIdentifier("data.editInLogbook")
    }
}

extension LogbookWindow {
    /// Whether one of the window's sheets is up; what a video asks for is shown when it closes.
    var hasASheetUp: Bool {
        model.startFinish != nil || model.turnNaming != nil || model.trackEdges != nil || model.trackDayRequest != nil
            || model.newDayRequested || exportingTelemetry != nil || renamingCar != nil || model.loggers.byHand != nil
    }

    func showRequestedTiming() {
        // One being placed for another session is not to be lost for it, nor any other sheet that is up: it waits, and
        // what is behind the sheet stays as it was.
        guard let id = RequestedTiming.shared.session, !hasASheetUp else { return }
        RequestedTiming.shared.session = nil
        // Asked for before the window had read the logbook, or for a session gone since.
        if model.entries.isEmpty { model.reload() }
        guard let entry = model.entries.first(where: { $0.id == id }) else { return }
        show(id)
        view = .sessions
        // A window just opened has to be there first.
        Task { model.startFinish = StartFinishRequest(entry: entry) }
    }
}
