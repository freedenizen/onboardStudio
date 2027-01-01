import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - What times a session's laps (#934)

extension LogbookModel {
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
        return problem(written, whereNothingIsTimed: .noLaps)
    }

    /// Times one session in runs between `lines` (#1021), as `retime` does by a line: in one step of Undo called `name`.
    func timeInRuns(
        _ id: UUID, between lines: RunLines, name: String, undo: UndoManager?
    ) async -> TimingProblem? {
        let entries = AppLogbook.shared.entries()
        let day = entry(id: id)?.trackDayID.flatMap(AppLogbook.shared.day)
        // One that was in laps counts its cones as its day does from now on.
        let written = await writeTiming(
            of: id, also: { entry in day.map { entry.takePenalty(from: $0) } },
            { entry, mappings, tracks in
                LogbookReferences.timeInRuns(
                    &entry, between: lines, through: mappings, tracks: tracks, among: entries)
            })
        keep(written, name: name, undo: undo)
        return problem(written, whereNothingIsTimed: .noRuns)
    }

    private func problem(
        _ written: LogbookFigureWriter.Written, whereNothingIsTimed none: TimingProblem
    ) -> TimingProblem? {
        switch written.notWritten {
        case .overtaken: return .overtaken
        case .notSaved: return .notSaved
        case nil: break
        }
        switch written.outcome {
        case .missing: return .fileNotRead
        case .unreadable: return none
        default: return nil
        }
    }

    /// Files a session timed by its circuit's line under another configuration, and times it by that one's
    /// (#983), as one step of Undo. Where that line does not time it, it is filed there with the laps it has.
    /// One at a time for each session: through `configurations`.
    private func file(_ id: UUID, under configuration: String?, undo: UndoManager?) async {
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

    /// The driver says which configuration a session drove. Chosen while an earlier choice is being read for, this
    /// is the one it ends with.
    func setConfiguration(of id: UUID, to configuration: String?, undo: UndoManager?) {
        guard var entry = entry(id: id), configurations.configuration(of: entry) != configuration else { return }
        guard !configurations.takes(entry) else {
            return configurations.choose(configuration, for: id) { [self] in await file(id, under: $0, undo: undo) }
        }
        entry.configuration = configuration
        edit("Change Configuration", undo: undo) { try $0.save(entry) }
    }

    /// What `save` writes at once of an edited entry; `nil` when nothing is left to write. A configuration that
    /// may have the session timed by another line takes its turn in `configurations`.
    func fieldsToSave(of edited: LogbookEntry, over latest: LogbookEntry, undo: UndoManager?) -> LogbookEntry? {
        configurations.take(edited, over: latest) { [self] in await file(latest.id, under: $0, undo: undo) }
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
        var changed = [written.replaced].compactMap(\.self)
        if let before = written.replaced, let now = written.entry, !now.isTimed(as: .init(before)) {
            // Lap 7 is another lap now, for those coached against it too.
            changed += (try? AppLogbook.shared.forgetLaps(ofSession: before.id)) ?? []
            // After Undo, what timed it may have to be found out again.
            timingSearch[before.id] = nil
        }
        reload()
        let after = changed.compactMap { entry(id: $0.id) }
        let change = LogbookChange(
            from: .init(entries: changed, days: [], cars: []), to: .init(entries: after, days: [], cars: []))
        register(change, name: name, undo: undo)
    }

    /// Finds out what timed a session of an earlier build, which did not note it, once a run and with no step of
    /// Undo: nothing else on it changes. One whose file was missing is looked at again once it is back.
    func lookForTiming(of id: UUID) async {
        guard let entry = entry(id: id) else { return }
        let last = timingSearch[id]
        let isDue = await Task.detached { TimingSearch.isDue(for: entry, after: last) }.value
        // Another view may have begun it meanwhile.
        guard isDue, timingSearch[id] == last else { return }
        timingSearch[id] = .underWay
        let written = await figureWriter.write(id, keepingModified: true) { entry, mappings, tracks in
            LogbookReferences.noteTiming(of: &entry, through: mappings, tracks: tracks)
        }
        if let entry = written.entry { replaceEntry(with: entry) }
        let isMissing = await Task.detached { entry.resolveFile() == nil }.value
        timingSearch[id] = isMissing ? .fileMissing : .foundNothing
    }
}
