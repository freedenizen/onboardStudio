import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - What times a session's laps (#934)

extension LogbookModel {
    /// Why a session was not timed another way.
    enum TimingProblem {
        case fileNotRead
        case noLaps

        var words: String {
            switch self {
            case .fileNotRead: LapsUnavailable.fileNotRead.words
            case .noLaps: "That gives the session no whole laps, so its laps are as they were."
            }
        }
    }

    /// What **Start/Finish and Sectors…** needs of a session; `nil` when its file cannot be read.
    func timingBasis(of id: UUID) async -> SessionTimingBasis? {
        guard let entry = entry(id: id) else { return nil }
        let (mappings, tracks) = (mappings, TrackLibrary.app)
        return await Task.detached(priority: .userInitiated) {
            LogbookReferences.timingBasis(of: entry, through: mappings, tracks: tracks)
        }.value
    }

    /// Times one session by `timing`, reading its laps from its file again, as one step of Undo called `name`.
    /// Says why when it could not; the session is then as it was.
    func retime(_ id: UUID, by timing: SessionTiming, name: String, undo: UndoManager?) async -> TimingProblem? {
        let written = await writeTiming(of: id) { entry, mappings, tracks in
            LogbookReferences.retime(&entry, by: timing, through: mappings, tracks: tracks)
        }
        keep(written, name: name, undo: undo)
        switch written.outcome {
        case .missing: return .fileNotRead
        case .unreadable: return .noLaps
        default: return nil
        }
    }

    /// Files a session timed by its circuit's line under another configuration, and times it by that one's
    /// (#983), as one step of Undo. Where that line does not time it, it is filed there with the laps it has.
    func changeConfiguration(of id: UUID, to configuration: String?, undo: UndoManager?) {
        Task {
            let written = await writeTiming(
                of: id, also: { $0.configuration = configuration },
                { entry, mappings, tracks in
                    LogbookReferences.file(&entry, underConfiguration: configuration, through: mappings, tracks: tracks)
                })
            keep(written, name: "Change Configuration", undo: undo)
            // Not written, or overtaken over and over: what the driver chose is kept, with the laps as they are.
            guard var entry = entry(id: id), entry.configuration != configuration else { return }
            entry.configuration = configuration
            edit("Change Configuration", undo: undo) { try $0.save(entry) }
        }
    }

    private func writeTiming(
        of id: UUID, also: (inout LogbookEntry) -> Void = { _ in }, _ read: @escaping LogbookFigureWriter.Read
    ) async -> LogbookFigureWriter.Written {
        retiming.insert(id)
        defer { retiming.remove(id) }
        return await figureWriter.write(id, keepingModified: false, withLaps: true, also: also, read)
    }

    /// Shows what was written and records it as an edit of that session alone: others may have been read again
    /// in the background while its file was.
    private func keep(_ written: LogbookFigureWriter.Written, name: String, undo: UndoManager?) {
        reload()
        guard let before = written.replaced, let after = entry(id: before.id) else { return }
        let change = LogbookChange(
            from: .init(entries: [before], days: [], cars: []), to: .init(entries: [after], days: [], cars: []))
        register(change, name: name, undo: undo)
    }

    /// Finds out what timed a session of an earlier build, which did not note it, once a run and with no step of
    /// Undo: nothing else on it changes.
    func lookForTiming(of id: UUID) async {
        guard let entry = entry(id: id), entry.lapTiming == nil, !entry.isRuns, !entry.laps.isEmpty,
            timingsLookedFor.insert(id).inserted
        else { return }
        let written = await figureWriter.write(id, keepingModified: true) { entry, mappings, tracks in
            LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks)
        }
        if let entry = written.entry { replaceEntry(with: entry) }
    }
}
