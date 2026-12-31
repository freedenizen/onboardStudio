import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

/// What the editor knows of the Logbook's laps of its data files (#934). The copies are in the file; none of this is.
struct LapFollowingState {
    /// The start and finish of runs each file and its session last had in common.
    var runs = RunAgreements()
    /// Files just added, timed as the Logbook times them, until they are entered there.
    var timed: [InputID: TimedFile] = [:]
    /// What the last compile read to be written to the Logbook, of files whose positions the video resamples or
    /// smooths: with them as recorded (#935).
    var recorded: [InputID: TelemetrySession] = [:]
    /// Files that could not be read to have the laps the video names renumbered: they take nothing at the compile
    /// that follows, and are asked about again at the one after.
    var held: Set<InputID> = []
    /// Files with laps of their own that are, by their bytes, the ones the Logbook has their session from.
    var ownFiles: [InputID: LogbookEntry.SourceFile] = [:]
    /// The question whether a file is to have the Logbook's laps, while it is asked.
    var offer: LapsOffer?
    /// The file read both ways for that, and one it was asked for that waits for the compile under way.
    var reading: InputID?
    var awaiting: InputID?
    /// What is asked before the circuit of a file is changed from here, and the change this window says the course of.
    var circuitAsking: Task<Void, Never>?
    var circuitAsk: VideoCircuitAsk?
    var circuitSaid: VideoCircuitChange?
}

// MARK: - Following the Logbook's laps, sectors and turns

extension EditorModel {
    /// What the Logbook has for the laps of session `id`; `nil` while nothing times it, and while what is kept for its
    /// circuit cannot be read.
    func lapSetup(ofSession id: UUID) -> SessionLapSetup? {
        logbookEntry(id).flatMap { entry in
            SessionLapSetup(of: entry) { try KeptTrackDefinitions.shared.definitionIfReadable(id: $0) }
        }
    }

    /// The same for a data file that has its laps from there; `nil` for one whose laps are the video's own, which it is
    /// too while nothing times its session.
    func lapSetup(of id: InputID) -> SessionLapSetup? {
        guard let settings = project.input(id)?.dataSettings, settings.followsLogbookLaps else { return nil }
        return settings.logbookEntryID.flatMap(lapSetup(ofSession:))
    }

    /// The session a data file has its laps from: what it has is not set in the video, also while what is kept for the
    /// circuit cannot be read. `nil` for a file whose laps are the video's own.
    func lapsSession(of id: InputID) -> LogbookEntry? {
        guard let settings = project.input(id)?.dataSettings, settings.followsLogbookLaps else { return nil }
        return settings.logbookEntryID.flatMap(logbookEntry).flatMap { $0.saysWhatTimesIt ? $0 : nil }
    }

    /// Files that follow, with a start and a finish changed here that are still to go to the Logbook.
    private var runsChangedHere: Set<InputID> {
        Set(
            document.project.dataInputs.filter { input in
                guard let settings = input.dataSettings, settings.followsLogbookLaps,
                    let entry = settings.logbookEntryID.flatMap(logbookEntry)
                else { return false }
                return laps.runs.step(of: input.id, video: RunLines(settings), session: entry) == .write
            }.map(\.id))
    }

    /// `held` are files that take nothing now.
    private func followingLaps(in project: Project, besides held: Set<InputID> = [])
        -> (project: Project, changes: [LapsRefresh])
    {
        var project = project
        let changes = project.followLaps(changedHere: runsChangedHere.union(held)) { lapSetup(ofSession: $0) }
        return (project, changes)
    }

    /// Takes the laps, the sectors and the turns the Logbook has now for every data file that follows them, before the
    /// files are read. Returns whether anything changed, which starts a compile of its own.
    ///
    /// As with the mapping it is no step of Undo, and leaves the document clean where it has them already. A lap that
    /// the video names by its number has another once its file is timed another way: the file is then read both ways
    /// first, and the numbers change with the laps. One that cannot be read then, as when it was moved, keeps the laps
    /// it had until it can.
    func followLaps() -> Bool {
        // Lines that an Undo brought back from before the session had others are not the driver's change.
        for (id, lines) in document.outOfDateRuns { laps.runs.agree(on: lines, of: id) }
        document.outOfDateRuns = [:]
        let held = laps.held
        laps.held = []
        guard document.project.dataInputs.contains(where: { $0.dataSettings?.followsLogbookLaps == true }) else {
            return false
        }
        let before = document.project
        let (after, changes) = followingLaps(in: before, besides: held)
        guard !changes.isEmpty else { return false }
        let remembersLaps = exportRangeChoice?.mode == "laps"
        let renumbered = changes.filter {
            $0.parts.contains(.laps) && (remembersLaps || before.namesLap(of: $0.input))
        }.map(\.input)
        guard !renumbered.isEmpty else {
            takeLaps(after, changes)
            return true
        }
        let location = location
        holdCompile(reading: after) { known in
            let (old, new) = await Task.detached(priority: .userInitiated) {
                let old = try? await ProjectCompiler.load(before, location: location, reusing: known)
                return (old, try? await ProjectCompiler.load(after, location: location, reusing: old ?? known))
            }.value
            // Something was changed meanwhile: the compile about to begin asks again.
            guard self.document.project.inputs == before.inputs,
                self.followingLaps(in: self.document.project, besides: held).project.inputs == after.inputs
            else { return new }
            let unread = renumbered.filter { old?.sessions[$0] == nil || new?.sessions[$0] == nil }
            self.laps.held = held.union(unread)
            var (project, changes) = self.followingLaps(in: self.document.project, besides: self.laps.held)
            guard let old, let new, !changes.isEmpty else { return new }
            for id in renumbered {
                guard let was = old.sessions[id], let now = new.sessions[id] else { continue }
                project.carryLaps(of: id, by: LapCarry(from: was, to: now))
            }
            self.carryExportedLaps(in: &project, from: old, to: new)
            self.takeLaps(project, changes)
            return new
        }
        return true
    }

    /// The laps the video was exported from last, in the file and as the export sheet remembers them.
    private func carryExportedLaps(
        in project: inout Project, from old: ProjectCompiler.LoadedProject, to new: ProjectCompiler.LoadedProject
    ) {
        // Of a file that could not be read, they stay with it.
        let first = project.dataInputs.first { laps.held.contains($0.id) || $0.id == old.lapsInput?.id }
        guard let first, !laps.held.contains(first.id) else { return }
        let carry = new.exportedLaps(from: old)
        project.carryExportedLaps(by: carry)
        guard var choice = exportRangeChoice, choice.mode == "laps" else { return }
        let range = carry?.range(from: choice.firstLap, to: choice.lastLap)
        if let range { (choice.firstLap, choice.lastLap) = (range.lowerBound, range.upperBound) }
        exportRangeChoice = range == nil ? nil : choice
    }

    private func takeLaps(_ project: Project, _ changes: [LapsRefresh]) {
        document.follow(project, name: "Follow the Logbook's Laps")
        if changes.marksEdited(added: following.added.clips(saves: document.saves)) { mapping.owesEditedMark = true }
        statusMessage = LapsFollowingWording.followed(changes)
        syncFromDocument()
    }

    // MARK: - While the window is open

    /// What the Logbook says of the laps of the video's files, for `LogbookFollower` to tell when it says another thing.
    struct LapsDue: Equatable {
        let files: [InputID: SessionLapSetup]
        /// Of the other sessions a lap is drawn from.
        let laps: [UUID: ListedLaps]
    }

    var lapsDue: LapsDue {
        let files = project.dataInputs.map(\.id).compactMap { id in lapSetup(of: id).map { (id, $0) } }
        let listed = (loaded?.logbookListedLaps ?? [:]).keys.compactMap { id in listedLaps(of: id).map { (id, $0) } }
        return LapsDue(
            files: Dictionary(files) { first, _ in first }, laps: Dictionary(listed) { first, _ in first })
    }

    func listedLaps(of session: UUID) -> ListedLaps? {
        logbookEntry(session).map { ListedLaps($0) { KeptTrackDefinitions.shared.definition(id: $0) } }
    }

    /// A session was timed another way, or a lap of it left out, or what is kept for its circuit changed: the files
    /// that follow take theirs, and a lap of another session is read again.
    func logbookLapsChanged() {
        let readsLapsAnew = (loaded?.logbookListedLaps ?? [:]).contains { session, read in
            listedLaps(of: session).map { $0 != read } ?? false
        }
        if readsLapsAnew || !followingLaps(in: document.project).changes.isEmpty { scheduleCompile() }
    }
}

// MARK: - Traffic marked on the session (#937)

extension EditorModel {
    /// The corners left out in each data file that reads its session's marks, as the Logbook has them now.
    var trafficDue: [InputID: [TrafficSpan]] {
        let marked = project.dataInputs.map(\.id).filter { project.marksSession(of: $0) != nil }
        return Dictionary(marked.map { id in (id, project.traffic(for: id) { logbookEntry($0) }) }) { first, _ in first
        }
    }

    /// A corner was marked in Coaching, or a mark taken back: what the picture says of the laps is worked out again.
    func logbookTrafficChanged() {
        guard let loaded else { return }
        if trafficDue.contains(where: { id, spans in loaded.sessions[id].map { $0.traffic != spans } ?? false }) {
            scheduleCompile()
        }
    }
}

// MARK: - A file just added

extension EditorModel {
    /// Times the files just added as the Logbook times one added to it, before they are entered there: a file with no
    /// laps of its own may have to be read by several lines, which is not for the main thread.
    func timeAddedFiles(in read: ProjectCompiler.LoadedProject) async {
        guard UserDefaults.standard.value(for: Preferences.logbookAutoAdd) else { return }
        let global = AttributeMappingTable.inSettings()
        let due = pendingLogbook.filter { !$0.isKeptOnSession }.compactMap { pending in
            guard let session = read.sessions[pending.id], let input = read.project.input(pending.id),
                let settings = input.dataSettings, !(pending.fromLogbook && settings.followsLogbookLaps)
            else { return nil as UntimedFile? }
            let mappings = read.project.mappingResolver(for: settings, allSessions: global)
            // Trimmed or mapped another way while it was being timed, it is timed again.
            guard laps.timed[pending.id]?.isOf(settings, mappings) != true else { return nil }
            return UntimedFile(
                id: pending.id, session: session, url: read.mediaURLs[pending.id] ?? dataFileURL(of: input),
                settings: settings, mappings: mappings)
        }
        guard !due.isEmpty else { return }
        let tracks = trackLibrary
        let timed = await Task.detached(priority: .userInitiated) {
            due.map { file in
                TimedFile(
                    of: file.session, at: file.url, settings: file.settings, mappings: file.mappings, tracks: tracks)
            }
        }.value
        for (file, timed) in zip(due, timed) { laps.timed[file.id] = timed }
    }

    /// Reads the files whose laps or runs are about to go to the Logbook once more with their positions as recorded,
    /// where the video resamples or smooths them (#935). Off the main thread, as a long log takes its time.
    func readAsRecorded(in read: ProjectCompiler.LoadedProject) async {
        let added = pendingLogbook.filter { !$0.isKeptOnSession }.map(\.id)
        let due = read.runsToReadAsRecorded(agreed: laps.runs, in: AppLogbook.shared).union(added)
        laps.recorded =
            read.sessions.contains { due.contains($0.key) && $0.value.positionsWorkedOn }
            ? await Task.detached(priority: .userInitiated) { read.asRecorded(due) }.value : [:]
    }

    private struct UntimedFile: Sendable {
        let id: InputID
        let session: TelemetrySession
        let url: URL
        let settings: DataInputSettings
        let mappings: AttributeMappingResolver
    }

    /// Has a file just added laps: those of its session, where it follows it and something times that; else what the
    /// video finds for itself, as for a file the Logbook does not have. It is part of adding the file.
    ///
    /// Returns what the status line says of laps that are the session's; `nil` where the video looks for its own.
    @discardableResult
    func setUpLaps(of id: InputID) -> String? {
        guard let settings = project.input(id)?.dataSettings, settings.followsLogbookLaps,
            let entry = settings.logbookEntryID.flatMap(logbookEntry)
        else {
            applyPendingTrackDefinition()
            return nil
        }
        if let setup = lapSetup(ofSession: entry.id) {
            if pendingTrackLookup == id { pendingTrackLookup = nil }
            asPartOfAdding([id]) {
                updateInput(id, name: "Use the Logbook's Laps") {
                    $0.takeLaps(sessions[id].map(setup.forAdding) ?? setup)
                }
                // Only now: the session's choices go by the numbers of its laps (#937).
                edit("Change Comparison") { $0.beginComparison(of: id, from: entry) }
            }
            laps.runs.agree(on: entry.runLines, of: id)
            let line = LapsFollowingWording.added(at: entry.circuitID == nil ? nil : entry.circuitTitle, setup)
            statusMessage = line
            return line
        }
        guard entry.isTimingUnknown, pendingTrackLookup == id else {
            applyPendingTrackDefinition()
            return nil
        }
        // An earlier build did not note what timed it: found out first, and only then guessed at here.
        pendingTrackLookup = nil
        Task { [weak self] in
            let logbook = LogbookModel.shared
            if !logbook.hasLoaded { logbook.reload() }
            await logbook.lookForTiming(of: entry.id)
            guard let self, project.input(id)?.dataSettings?.followsLogbookLaps == true else { return }
            guard lapSetup(ofSession: entry.id) == nil else { return scheduleCompile() }
            // Not by way of `pendingTrackLookup`: another file may have been added meanwhile.
            lookUpTrack(ofAdded: id)
        }
        return nil
    }
}

// MARK: - Runs, which are set in the video and kept on the session (#552)

extension EditorModel {
    /// Called after every compile: a start and a finish changed here are the session's from now on, and it is read by
    /// them. For a file that has its laps from the Logbook; what was changed there has been taken before the compile.
    func keepRunsInLogbook() {
        let logbook = AppLogbook.shared
        var changed = false
        for input in project.dataInputs {
            guard let settings = input.dataSettings, settings.followsLogbookLaps, let session = sessions[input.id],
                var entry = settings.logbookEntryID.flatMap({ logbook.entry(id: $0) })
            else { continue }
            let lines = RunLines(settings)
            // Read as it is set now: a file whose lines have just been given to it is about to be read by them.
            guard let read = loaded?.project.input(input.id)?.dataSettings, RunLines(read) == lines else { continue }
            switch laps.runs.step(of: input.id, video: lines, session: entry) {
            case .none: break
            // Taken before the next compile, once its circuit's definition can be read.
            case .take: continue
            case .write:
                // One whose file could not be read as recorded is still to be written.
                let recorded = laps.recorded[input.id] ?? session
                guard
                    ProjectLogbook.keep(
                        runsOf: settings, read: recorded, on: &entry, in: logbook, tracks: trackLibrary),
                    (try? logbook.save(entry)) != nil
                else { continue }
                changed = true
            }
            laps.runs.agree(on: lines, of: input.id)
        }
        if changed { LogbookModel.shared.reload() }
    }
}
