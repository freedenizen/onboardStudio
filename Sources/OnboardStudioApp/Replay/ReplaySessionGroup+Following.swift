import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// The Analysis and Replay windows following the Logbook: a session on show read through another attribute mapping
// (#931), or timed another way (#934).

extension ReplaySessionGroup {
    /// Whether the laps on offer are of another timing than `latest`, the session as the Logbook has it.
    func isTimedOtherwise(than latest: LogbookEntry) -> Bool {
        entry.map { !latest.isTimed(as: .init($0)) } ?? false
    }

    /// Whether it has to follow `latest`: it was read, or lists laps of another timing. One only listed is not
    /// drawn, and another mapping changes nothing of it.
    func follows(_ latest: LogbookEntry) -> Bool { session != nil || isTimedOtherwise(than: latest) }

    /// The session as the Logbook has it now, with its file read again if it had been; `nil` when there is
    /// nothing to follow, or it was timed another way again meanwhile, which has it followed once more.
    @MainActor func latest() async -> (entry: LogbookEntry, read: TelemetrySession?)? {
        let logbook = LogbookModel.shared
        guard let id = entry?.id, let asked = logbook.entry(id: id) else { return nil }
        guard session != nil else { return (asked, nil) }
        guard let read = await logbook.session(for: asked), let entry = logbook.entry(id: id),
            entry.isTimed(as: .init(asked))
        else { return nil }
        return (entry, read)
    }

    /// Lists the laps the session has now, `read` being its file when that had been read, and says what is chosen
    /// then of `chosen` (`OfferedLaps.chosen(_:of:before:)`).
    mutating func follow(_ latest: LogbookEntry, read: TelemetrySession?, chosen: [String]) -> [String] {
        guard isTimedOtherwise(than: latest) else {
            if let read { session = read }
            return chosen
        }
        let old = session.map(OfferedLaps.init(of:)) ?? OfferedLaps(of: entry ?? latest)
        let new = read.map(OfferedLaps.init(of:)) ?? OfferedLaps(of: latest)
        session = read
        entry = latest
        bestLapNumber = latest.bestLapNumber
        choices = ReplayLapChoice.all(new, of: id)
        return new.chosen(chosen, of: id, before: old)
    }
}

extension ReplaySessionGroup {
    /// Those of `groups` that have to follow a change of the sessions `ids`.
    @MainActor static func following(_ ids: Set<UUID>, in groups: [ReplaySessionGroup]) -> [ReplaySessionGroup] {
        groups.filter { group in
            guard let id = group.entry?.id, ids.contains(id), let latest = LogbookModel.shared.entry(id: id) else {
                return false
            }
            return group.follows(latest)
        }
    }
}

extension LapAnalysisModel {
    /// These Logbook sessions are read or timed another way now: the ones on show are read again, the laps chosen
    /// drawn as they were until then, and staying chosen if the session still has them. One that could not be shown
    /// is asked for again: it may have its laps now, or its file (#981).
    func sessionsChanged(_ ids: Set<UUID>) {
        let logbook = LogbookModel.shared
        if problem != nil, groups.isEmpty, case .logbook(let id) = kind, ids.contains(id),
            let entry = logbook.entry(id: id)
        {
            return show(entry: entry, laps: preferredLaps, other: preferredOther)
        }
        let shown = ReplaySessionGroup.following(ids, in: groups)
        guard !shown.isEmpty else { return }
        // The laps that were asked for by number are not those any more.
        let retimed = Set(
            shown.filter { group in
                group.entry.flatMap { logbook.entry(id: $0.id) }.map(group.isTimedOtherwise(than:)) ?? false
            }.map(\.id))
        let isHomeRetimed = shown.contains { $0.isHome && retimed.contains($0.id) }
        let isOtherRetimed = preferredOther.map { retimed.contains($0.entry.uuidString) } ?? false
        if isHomeRetimed { preferredLaps = [] }
        if isOtherRetimed { preferredOther?.lap = nil }
        Task { @MainActor in
            for group in shown { await follow(group) }
            // Coaching asked for its own meanwhile, by the numbers the laps have now.
            if isHomeRetimed && !preferredLaps.isEmpty || isOtherRetimed && preferredOther?.lap != nil {
                chooseDefaults()
            } else {
                rebuild()
            }
        }
    }

    private func follow(_ group: ReplaySessionGroup) async {
        guard let latest = await group.latest(), let index = groups.firstIndex(where: { $0.id == group.id }) else {
            return
        }
        chosen = groups[index].follow(latest.entry, read: latest.read, chosen: chosen)
    }
}

extension ReplayModel {
    /// As the Analysis view's; a closed window asks when it opens.
    func sessionsChanged(_ ids: Set<UUID>) {
        if let entry = entryNotShown, ids.contains(entry.id) { return isWindowClosed ? () : show(entry: entry) }
        let shown = ReplaySessionGroup.following(ids, in: groups)
        guard !shown.isEmpty else { return }
        Task { @MainActor in
            for group in shown {
                guard let latest = await group.latest(), let index = groups.firstIndex(where: { $0.id == group.id })
                else { continue }
                // The car followed was one of the laps that are others now.
                if groups[index].isTimedOtherwise(than: latest.entry) { followed = nil }
                chosen = groups[index].follow(latest.entry, read: latest.read, chosen: chosen)
            }
            track = nil
            rebuild()
        }
    }
}
