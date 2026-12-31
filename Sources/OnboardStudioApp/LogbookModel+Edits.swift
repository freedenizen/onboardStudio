import ProjectModel
import SwiftUI
import TelemetryKit

/// The Logbook's edits, each one step of Edit ▸ Undo in the Logbook window, named for what it did
/// (#454). Logbook files are not a document, and every edit used to go straight to disk with no way
/// back: a session removed by mistake had to be added again, and a mistaken import put right one
/// session at a time. An edit is recorded as what it changed (`LogbookChange`), so taking it back
/// leaves alone what the Coaching window or an import wrote since.
///
/// The undo manager is the Logbook window's, passed by the window: an edit made from a project's
/// window or the Coaching window is not one of the Logbook's, and on a project's undo manager it
/// would mark the document edited.
extension LogbookModel {
    /// Does `body` to the logbook and shows the result, as one edit called `name` when there is an
    /// undo manager to record it with.
    func edit(_ name: String, undo: UndoManager?, _ body: (Logbook) throws -> Void) {
        let logbook = AppLogbook.shared
        let before = undo == nil ? nil : logbook.snapshot()
        let marked = marksSessions()
        try? body(logbook)
        reload()
        if let before { record(name, since: before, undo: undo) }
        if isElsewhere(undo) { reviseMarksSteps(from: marked) }
    }

    /// Whether an edit recorded with `undo` is no step of the window's Undo: Coaching's and a video's are not.
    private func isElsewhere(_ undo: UndoManager?) -> Bool { undo == nil || undo !== windowUndo }

    /// What changed since `before`, recorded as one edit: for work done in steps of its own, as an
    /// import is. The model must have been reloaded since.
    func record(
        _ name: String, since before: LogbookChange.Snapshot, renaming: Garage.Renaming? = nil, undo: UndoManager?
    ) {
        let now = LogbookChange.Snapshot(entries: entries, days: days, cars: cars)
        let change = LogbookChange(from: before, to: now, renaming: renaming)
        register(change, name: name, undo: undo)
    }

    func register(_ change: LogbookChange, name: String, undo: UndoManager?) {
        guard let undo, !change.isEmpty else { return }
        undo.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                let marked = model.marksSessions()
                let made = try? AppLogbook.shared.apply(change.reversed)
                if let renaming = made?.renaming { model.attributeSubject.follow(renaming) }
                model.reload()
                ClipLineUps.shared.placedAnew(change.clipsPlacedAnew)
                // Registered while undoing, so it is Redo's.
                model.register(made ?? change.reversed, name: name, undo: undo)
                if model.isElsewhere(undo) { model.reviseMarksSteps(from: marked) }
            }
        }
        undo.setActionName(name)
    }

    // MARK: - The edits

    /// Writes an edited entry — its car and driver (#453), its conditions and notes (#348) — and
    /// shows it; with the Logbook window's undo manager, as a step of its Undo (#454).
    ///
    /// What was read from its file stays as the Logbook has it now, whenever the window took hold of
    /// `edited`. Another configuration may have the session timed by another line (`fieldsToSave`).
    func save(_ edited: LogbookEntry, undo: UndoManager? = nil) {
        let latest = entry(id: edited.id)
        guard let entry = latest.map({ fieldsToSave(of: edited, over: $0, undo: undo) }) ?? edited else { return }
        edit(latest.map { LogbookEditName.of($0, entry) } ?? "Change Session", undo: undo) { logbook in
            try logbook.save(entry)
            try logbook.addToGarage(entry.car)
        }
    }

    /// Keeps what the session is coached with — its lap, what that is compared with, its traffic marks — as a step of
    /// `undo`, the Coaching window's (#937). Taking it back puts back these alone, and leaves what the Logbook's window
    /// changed since.
    func saveCoaching(_ settings: CoachingSettings?, of given: LogbookEntry, name: String, undo: UndoManager?) {
        // On the entry as it is: the one given may be from before its laps were timed another way (#934).
        var entry = entry(id: given.id) ?? given
        let before = entry.coaching
        guard before != settings else { return }
        entry.coaching = settings
        if undo != nil { coachingSteps.expect(settings, on: entry) }
        save(entry)
        // Kept as it was, there is nothing to take back.
        guard let undo, let now = self.entry(id: given.id), now.coaching == settings else { return }
        // Gone once the choices are changed elsewhere, or lap 7 is another lap (`CoachingSteps`), and a session
        // removed is not brought back by this.
        coachingSteps.record(name, of: given.id, undo: undo) { [weak self, weak undo] in
            guard let self, let now = self.entry(id: given.id), now.coaching == settings else { return }
            saveCoaching(before, of: now, name: name, undo: undo)
        }
    }

    /// Writes an edited day — its car, driver, conditions, notes, clips — and shows it. A change
    /// of car or driver goes to the sessions that took them from the day (#453). One step of Undo
    /// in the Logbook window, named for the field (#454). With `noteSetup`, the day's setup goes
    /// onto its sessions with none as well, in the same step (#840).
    func saveDay(_ day: TrackDay, noteSetup: Bool = false, undo: UndoManager? = nil) {
        let old = days.first { $0.id == day.id }
        var name = old.map { LogbookEditName.of($0, day) } ?? "Change Track Day"
        if noteSetup, old == day {
            name = LogbookEditName.notingSetup(Logbook.sessionsWithNoSetup(on: day, in: entries).count)
        }
        edit(name, undo: undo) { logbook in
            // Done pressed only to note a setup already on the day leaves the day as it was.
            if !noteSetup || old != day {
                try logbook.updateDay(day)
                try logbook.addToGarage(day.car)
            }
            if noteSetup { try logbook.noteSetup(of: day) }
        }
    }

    func remove(_ ids: [UUID], undo: UndoManager?) {
        edit(LogbookEditName.removing(ids.count), undo: undo) { logbook in
            for id in ids { try logbook.remove(id: id) }
        }
    }

    func removeDay(_ day: TrackDay, undo: UndoManager?) {
        edit("Remove Track Day", undo: undo) { try $0.removeDay(id: day.id, andSessions: true) }
    }

    func move(_ ids: [UUID], toDay day: UUID, undo: UndoManager?) {
        edit(LogbookEditName.moving(ids.count), undo: undo) { try $0.move(ids, toDay: day) }
    }

    /// Each session onto the day its own date and circuit say.
    func moveToOwnDays(_ ids: [UUID], undo: UndoManager?) {
        edit(LogbookEditName.moving(ids.count), undo: undo) { try $0.moveToOwnDays(ids) }
    }

    /// The car of several sessions at once, typed or chosen in the detail of a selection.
    func setCar(_ car: String, ofSessions ids: [UUID], undo: UndoManager?) {
        let name = car.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        edit("Change Car", undo: undo) { logbook in
            for var entry in logbook.entries() where ids.contains(entry.id) && entry.car != name {
                entry.car = name
                try logbook.save(entry)
            }
            try logbook.addToGarage(name)
        }
    }

    // MARK: - Laps that do not count (#554)

    /// Leaves lap `number` of the session out for `reason`, or counts it again when `reason` is
    /// `nil`, and reads its best, optimal and rolling laps and its corners again without it: one
    /// step of Undo, "Leave Lap 7 Out" or "Count Lap 7". Says why when the session's laps could not
    /// be read, which the figures need; the lap is then as it was.
    @discardableResult
    func markLap(_ number: Int, of entryID: UUID, as reason: LapMark.Reason?, undo: UndoManager?) async
        -> LapsUnavailable?
    {
        guard let entry = entry(id: entryID), let session = await session(for: entry) else {
            return .fileNotRead
        }
        // The entry as it is now: reading the file may have taken long enough for another edit.
        guard var changed = AppLogbook.shared.entry(id: entryID) else { return .fileNotRead }
        if let why = LapsUnavailable(changed, readAs: session) { return why }
        guard changed.markLap(number, as: reason, in: session) else { return nil }
        let name = reason == nil ? "Count Lap \(number)" : "Leave Lap \(number) Out"
        edit(name, undo: undo) { try $0.save(changed) }
        return nil
    }

    /// The entry with `id`, from the logbook as last shown, or from its file when the Logbook has
    /// not been read yet — a project opened on its own.
    func entry(id: UUID) -> LogbookEntry? {
        hasLoaded ? entries.first { $0.id == id } : AppLogbook.shared.entry(id: id)
    }

    // MARK: - Courses (#552)

    /// The logbook's courses, one tag each, by name.
    var courses: [CourseTag] {
        var seen: [UUID: CourseTag] = [:]
        for entry in entries { if let course = entry.course { seen[course.id] = course } }
        return seen.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Renames a course on every session driven on it.
    func renameCourse(_ id: UUID, to name: String, undo: UndoManager?) {
        edit("Rename Course", undo: undo) { logbook in
            for var entry in logbook.entries() where entry.course?.id == id {
                entry.course?.name = name
                try logbook.save(entry)
            }
        }
    }

    /// Puts sessions on `course`: the driver saying they were on the same course as another.
    func move(_ ids: [UUID], toCourse course: CourseTag, undo: UndoManager?) {
        edit("Change Course", undo: undo) { logbook in
            for var entry in logbook.entries() where ids.contains(entry.id) && entry.isRuns {
                entry.course = course
                try logbook.save(entry)
            }
        }
    }

    /// Puts sessions on a course of their own, named for the first one's day.
    func separateCourse(_ ids: [UUID], undo: UndoManager?) {
        edit("New Course", undo: undo) { logbook in
            let chosen = logbook.entries().filter { ids.contains($0.id) && $0.isRuns }
            let course = CourseTag(name: RunCourse.defaultName(for: chosen.compactMap(\.date).min()))
            for var entry in chosen {
                entry.course = course
                try logbook.save(entry)
            }
        }
    }
}
