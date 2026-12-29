import Foundation

/// Why the Attributes window has nothing to show, in the words of the view that is on show: on its Processing view
/// nothing is mapped (#1041).
extension AttributeWindowPlace.Loss {
    public func title(onProcessing: Bool) -> String {
        switch self {
        case .carGone: "Car Not in the Logbook"
        case .sessionGone: "Session Not in the Logbook"
        case .sessionMoved(_, let car): car == nil ? "No Car Named" : "Session in Another Car"
        case .videoClosed: "Video Closed"
        case .fileGone: "File Not in This Video"
        case .followsLogbook: onProcessing ? "Chosen in the Video" : "Mapped in the Logbook"
        case .unknown: "Nothing Chosen"
        }
    }

    /// What became of the level, and where to go on.
    public func explanation(onProcessing: Bool) -> String {
        guard onProcessing else { return "\(mappingReason) Choose in the sidebar who the mapping is for." }
        return processingReason ?? "\(lost(onProcessing: true)) Choose in the sidebar whose data to set this for."
    }

    private var mappingReason: String {
        switch self {
        case .followsLogbook: "This video follows the Logbook's mapping of its session."
        case .unknown: "There is no car or session to map."
        default: lost(onProcessing: false)
        }
    }

    /// Whole, with where to go on: neither is a matter of the sidebar alone.
    private var processingReason: String? {
        switch self {
        case .followsLogbook:
            "Select the data file in the video: under Processing, its inspector says whether it is worked on as its "
                + "session is in the Logbook or in the video’s own way."
        case .unknown:
            "To set how a session’s data is worked on, or that of every session in its car, choose the session in the "
                + "Logbook and open this window from it. All Sessions, in the sidebar, has the calculated fields of "
                + "them all."
        default: nil
        }
    }

    private func lost(onProcessing: Bool) -> String {
        let had = onProcessing ? "had here" : "were mapping"
        func from(_ car: String) -> String { onProcessing ? "You had \(car) here." : "You were mapping \(car)." }
        return switch self {
        case .carGone(let car): "\(car) is not in the Logbook any more."
        case .sessionGone: "The session you \(had) has been taken out of the Logbook."
        case .sessionMoved(let old, let new?): "\(from(old)) The session is in \(new) now."
        case .sessionMoved(let old, nil): "\(from(old)) The session names no car now."
        case .videoClosed: "The video you \(had) is not open any more."
        case .fileGone: "The data file you \(had) is not in the video in front."
        case .followsLogbook, .unknown: ""
        }
    }
}

extension MappingReadingQueue {
    /// What the foot of the Attributes window and of the Logbook's list says of the reading.
    public var line: String {
        if isReading {
            return total == 1
                ? "Reading 1 session again…" : "Reading \(min(done + 1, total)) of \(total) sessions again…"
        }
        return unread.count == 1
            ? "The figures of 1 session are from before the last change: its file is missing or cannot be read."
            : "The figures of \(unread.count) sessions are from before the last change: their files are missing or "
                + "cannot be read."
    }
}
