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
    func showRequestedTiming() {
        guard let id = RequestedTiming.shared.session else { return }
        RequestedTiming.shared.session = nil
        // Asked for before the window had read the logbook, or for a session gone since.
        if model.entries.isEmpty { model.reload() }
        guard let entry = model.entries.first(where: { $0.id == id }) else { return }
        show(id)
        view = .sessions
        // One being placed for another session is not to be lost for it. A window just opened has to be there first.
        guard model.startFinish == nil else { return }
        Task { model.startFinish = StartFinishRequest(entry: entry) }
    }
}
