import ProjectModel
import SwiftUI

// MARK: - A session's detail

extension LogbookWindow {
    /// The session's number on its day, as the table's Session column has it, and of how many (#773).
    func numberOnDay(of entry: LogbookEntry) -> (number: Int, of: Int)? {
        guard let dayID = entry.trackDayID else { return nil }
        let day = model.entries.filter { $0.trackDayID == dayID }
        return LogbookEntry.sessionNumbers(in: day)[entry.id].map { ($0, day.count) }
    }

    /// The selected session: its numbers, its laps, and what can be done with it.
    func detail(of entry: LogbookEntry) -> some View {
        LogbookDetail(
            entry: entry, clips: model.clips(of: entry), hasProject: active.editor != nil,
            templates: LogbookModel.templates, newProject: { openAsProject(entry, template: $0) },
            coach: { coach(entry) },
            compare: { compare(entry, with: $0) }, comparisons: comparisons(for: entry),
            debrief: {
                model.openAsProject(entry, template: ProjectTemplate.coachingDebrief, then: .debrief)
            },
            replay: { ReplayWindow.open(openWindow, entry: entry) },
            analyse: { AnalysisWindow.open(openWindow, entry: entry) },
            lineUp: { model.lineUp(entry, clip: $0) },
            mapAttributes: { AttributeMappingWindow.open(openWindow, entry: entry) },
            exportTelemetry: { exportingTelemetry = entry },
            addLogger: { addLogger(to: entry) },
            addToProject: { addToCurrentProject(entry) },
            save: { changed in
                // Not a session removed while its field was being typed in (#758).
                if model.entries.contains(where: { $0.id == changed.id }) { model.save(changed, undo: undoManager) }
            },
            gripLimit: model.gripLimit(for: entry, temperature: units.temperature),
            knownCars: model.knownCars,
            knownConfigurations: LogbookFilter.configurations(
                at: LogbookFilter.venueKey(of: entry), in: model.entries, definitions: model.trackDefinitions),
            personalBest: PersonalBests.best(in: model.entries, circuitKey: circuitKey(of: entry)),
            visits: PersonalBests.trackDays(in: model.entries, circuitKey: circuitKey(of: entry)),
            numberOnDay: numberOnDay(of: entry),
            otherCourses: otherCourses(than: entry),
            renameCourse: { name in entry.course.map { model.renameCourse($0.id, to: name, undo: undoManager) } },
            joinCourse: { model.move([entry.id], toCourse: $0, undo: undoManager) },
            separateCourse: { model.separateCourse([entry.id], undo: undoManager) },
            measurePerformance: { await model.measurePerformance($0, of: entry, undo: undoManager) },
            readSplits: { await model.readSplits(of: entry) },
            markLap: { number, reason in await model.markLap(number, of: entry.id, as: reason, undo: undoManager) }
        )
        // A detail of its own for each session (#758): it starts at its top, with the session's name
        // and its Car field in view, and a field typed in and not committed is committed by the
        // view that shows its session, as it goes, rather than reloaded with the next one's.
        .id(entry.id)
    }

    /// The courses another session could be on instead of this one's: those at its venue first.
    func otherCourses(than entry: LogbookEntry) -> [CourseTag] {
        let venue = LogbookFilter.venueKey(of: entry)
        let here = Set(model.entries.filter { LogbookFilter.venueKey(of: $0) == venue }.compactMap(\.course?.id))
        let others = model.courses.filter { $0.id != entry.course?.id }
        return others.filter { here.contains($0.id) } + others.filter { !here.contains($0.id) }
    }

    func circuitKey(of entry: LogbookEntry) -> String { LogbookFilter.circuitKey(of: entry) }
}
