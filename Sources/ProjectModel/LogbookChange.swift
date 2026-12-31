import Foundation

/// One edit of the logbook, as what it changed (#454): each session and day it touched, and the
/// garage, before and after. Edit ▸ Undo puts back what differs between the two on exactly these, and
/// nothing else (#1076): what the Coaching window or a video wrote since, on another session or on the
/// same one, is left as it is.
public struct LogbookChange: Sendable, Equatable {
    /// The logbook as read at one moment.
    public struct Snapshot: Sendable, Equatable {
        public var entries: [LogbookEntry]
        public var days: [TrackDay]
        public var cars: [Car]

        public init(entries: [LogbookEntry], days: [TrackDay], cars: [Car]) {
            self.entries = entries
            self.days = days
            self.cars = cars
        }
    }

    /// One thing before and after the edit; `nil` where it did not exist.
    public struct Pair<Value: Sendable & Equatable>: Sendable, Equatable {
        public var before: Value?
        public var after: Value?
    }

    public private(set) var entries: [UUID: Pair<LogbookEntry>] = [:]
    public private(set) var days: [UUID: Pair<TrackDay>] = [:]
    public private(set) var garage: Pair<[Car]>?

    /// The rows it changed in the mapping for all sessions (#931), which is in Settings. Row by row,
    /// so taking the edit back leaves alone what the Attributes window of a video wrote there since.
    public private(set) var allSessionsMapping: [String: Pair<AttributeMapping>] = [:]
    /// The calculated fields it changed there (#935), taken back one by one for the same reason.
    public private(set) var allSessionsFields: Pair<DataProcessing>?

    /// The car it renamed, if it did (#932). Two readings of the garage do not say that one car was made one
    /// with another, only that it is not there.
    public private(set) var renaming: Garage.Renaming?

    /// What changed between two readings of the logbook, and of the mapping for all sessions when the
    /// edit could reach it.
    public init(
        from before: Snapshot, to after: Snapshot, allSessions old: AttributeMappingTable = AttributeMappingTable(),
        becoming new: AttributeMappingTable? = nil, fields: (old: DataProcessing, new: DataProcessing)? = nil,
        renaming: Garage.Renaming? = nil
    ) {
        self.renaming = renaming
        if let fields, fields.old != fields.new {
            allSessionsFields = Pair(before: fields.old, after: fields.new)
        }
        entries = Self.pairs(before.entries, after.entries)
        days = Self.pairs(before.days, after.days)
        if before.cars != after.cars { garage = Pair(before: before.cars, after: after.cars) }
        guard let new else { return }
        for role in Set(old.rows.keys).union(new.rows.keys) where old[role] != new[role] {
            allSessionsMapping[role] = Pair(before: old[role], after: new[role])
        }
    }

    /// An edit of one session, from `before` to `after`.
    public init(of before: LogbookEntry, to after: LogbookEntry) {
        self.init(
            from: Snapshot(entries: [before], days: [], cars: []), to: Snapshot(entries: [after], days: [], cars: []))
    }

    /// Whether writing this on the session `entry`, as it is, would make anything else of it.
    public func alters(_ entry: LogbookEntry) -> Bool {
        guard let pair = entries[entry.id], let before = pair.before, let after = pair.after else { return false }
        var made = entry.taking(from: before, to: after)
        // Choices that are all as they begin are none.
        let none = CoachingSettings(dataInputID: InputID(entry.id))
        if (made.coaching ?? none) == (entry.coaching ?? none) { made.coaching = entry.coaching }
        made.modified = entry.modified
        return made != entry
    }

    private init(
        entries: [UUID: Pair<LogbookEntry>], days: [UUID: Pair<TrackDay>], garage: Pair<[Car]>?,
        allSessionsMapping: [String: Pair<AttributeMapping>], allSessionsFields: Pair<DataProcessing>?,
        renaming: Garage.Renaming?
    ) {
        self.renaming = renaming
        self.allSessionsFields = allSessionsFields
        self.allSessionsMapping = allSessionsMapping
        self.entries = entries
        self.days = days
        self.garage = garage
    }

    private static func pairs<T: Identifiable<UUID> & Sendable & Equatable>(_ before: [T], _ after: [T])
        -> [UUID: Pair<T>]
    {
        let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let new = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var pairs: [UUID: Pair<T>] = [:]
        for id in Set(old.keys).union(new.keys) where old[id] != new[id] {
            pairs[id] = Pair(before: old[id], after: new[id])
        }
        return pairs
    }

    public var isEmpty: Bool {
        entries.isEmpty && days.isEmpty && garage == nil && allSessionsMapping.isEmpty && allSessionsFields == nil
    }

    /// The clips this moved against their sessions or gave to another (#928), each with the sessions
    /// it had before and after: what shows their picture has to look again.
    public var clipsPlacedAnew: [UUID: Set<UUID>] {
        var found: [UUID: Set<UUID>] = [:]
        for pair in days.values {
            let before = Dictionary((pair.before?.clips ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for clip in pair.after?.clips ?? [] {
                guard let old = before[clip.id], old.lineUp != clip.lineUp || old.sessionID != clip.sessionID else {
                    continue
                }
                found[clip.id] = Set([old.sessionID, clip.sessionID].compactMap(\.self))
            }
        }
        return found
    }

    /// The edit taken back: what Undo writes, and then what Redo writes again.
    public var reversed: LogbookChange {
        LogbookChange(
            entries: entries.mapValues { Pair(before: $0.after, after: $0.before) },
            days: days.mapValues { Pair(before: $0.after, after: $0.before) },
            garage: garage.map { Pair(before: $0.after, after: $0.before) },
            allSessionsMapping: allSessionsMapping.mapValues { Pair(before: $0.after, after: $0.before) },
            allSessionsFields: allSessionsFields.map { Pair(before: $0.after, after: $0.before) },
            renaming: renaming?.reversed)
    }

    /// The change as it was made to the session `id`, whose other loggers had been lined up since: from the line-ups
    /// that were `found` there to the ones `written` (#936), so that what takes this back has those back. Nothing else
    /// of the session is changed in it: a mapping written since is not this change's.
    fileprivate mutating func made(to id: UUID, from found: LogbookEntry, writing written: LogbookEntry) {
        guard var pair = entries[id] else { return }
        pair.before = pair.before?.keepingLineUps(of: found)
        pair.after = pair.after?.keepingLineUps(of: written)
        entries[id] = pair
    }

    /// The change as it was made to a garage that had moved on: from the cars there were to the ones
    /// written.
    fileprivate func made(from before: [Car], to after: [Car]) -> LogbookChange {
        var change = self
        change.garage = before == after ? nil : Pair(before: before, after: after)
        return change
    }
}

extension Logbook {
    /// The logbook as it is on disk now.
    public func snapshot() -> LogbookChange.Snapshot {
        LogbookChange.Snapshot(entries: entries(), days: days(), cars: cars())
    }

    /// Writes the `after` side of the change: on each session and day what the change made of it, field by field, and
    /// nothing else (#1076). What something else wrote there since stays: a corner marked in Coaching, the weather
    /// looked up, a video made from it (`EditSince`). One nothing was written on is as it was then, with its own
    /// modification date. One that did not exist is taken out whole, and one that was taken out comes back whole.
    ///
    /// An attribute mapping, and how the data is worked on, is written only where the change is what last wrote it:
    /// mappings have an Undo of their own (`LogbookMappingUndo`), so one made since may still be there when an edit
    /// from before it is taken back (#932, #935). So are how the sessions' other loggers are lined up (#936). What was
    /// read from a session's file is of one reading, and goes together (`LogbookEntry.reading(from:to:)`, #934).
    ///
    /// Returns the change with the garage, and how the sessions' other loggers are lined up (#936), as they were found
    /// and left: what the step that takes this one back is made of.
    @discardableResult
    public func apply(_ change: LogbookChange, defaults: UserDefaults = .standard) throws -> LogbookChange {
        var change = change
        var moved: [UUID: (from: UUID, to: UUID)] = [:]
        for (id, pair) in change.entries {
            if var entry = pair.after {
                if let now = self.entry(id: id) {
                    if let before = pair.before {
                        entry = now.taking(from: before, to: entry)
                    } else {
                        entry.ownMapping = now.ownMapping.changing(AttributeMappingTable(), to: entry.ownMapping)
                        entry.ownProcessing = now.ownProcessing.changing(DataProcessing(), to: entry.ownProcessing)
                    }
                    // Another logger lined up since (#936).
                    entry = entry.keepingLineUps(of: now, madeSince: pair.before)
                    change.made(to: id, from: now, writing: entry)
                    if let from = now.trackDayID, let to = entry.trackDayID, from != to { moved[id] = (from, to) }
                }
                try save(entry, keepingModified: true)
            } else {
                try remove(id: id)
            }
        }
        try writeDays(of: change, moved: moved)
        let now = cars()
        if let cars = Self.garage(now, changedBy: change) {
            try saveCars(cars)
            change = change.made(from: now, to: cars)
        }
        if !change.allSessionsMapping.isEmpty {
            AttributeMappingTable.inSettings(defaults)
                .setting(change.allSessionsMapping.mapValues { $0.after ?? AttributeMapping() })
                .keepInSettings(defaults)
        }
        if let fields = change.allSessionsFields {
            DataProcessing.inSettings(defaults)
                .changing(fields.before ?? DataProcessing(), to: fields.after ?? DataProcessing())
                .keepInSettings(defaults)
        }
        return change
    }
}

extension Logbook {
    /// The garage `now` with the change made to it; `nil` where the change is not of the garage.
    ///
    /// A car with no record when it was made one with another left the garage out of that edit. It may have been given
    /// one since, by its first mapping (#990), and the two are then joined as `renameCar` would now.
    private static func garage(_ now: [Car], changedBy change: LogbookChange) -> [Car]? {
        if let pair = change.garage { return garage(now, changing: pair, renaming: change.renaming) }
        guard let renaming = change.renaming, renaming.madeOne, !renaming.isTakenBack,
            Garage.car(named: renaming.old, in: now) != nil
        else { return nil }
        var cars = now
        Garage.rename(renaming.old, to: renaming.new, in: &cars)
        return cars
    }

    /// The garage `now` with the change made to it: as it was then, but for the mappings written since,
    /// on a car it has or on one that has come in.
    private static func garage(
        _ now: [Car], changing pair: LogbookChange.Pair<[Car]>, renaming: Garage.Renaming?
    ) -> [Car] {
        let (before, after) = (pair.before ?? [], pair.after ?? [])
        func own(_ id: UUID) -> Car { before.first { $0.id == id } ?? Car(name: "") }
        var cars = after
        for (index, car) in after.enumerated() {
            guard let current = now.first(where: { $0.id == car.id }) ?? Garage.car(named: car.name, in: now)
            else { continue }
            let old = own(car.id)
            cars[index].attributeMappings = current.attributeMappings.changing(
                old.attributeMappings, to: car.attributeMappings)
            cars[index].processing = current.processing.changing(old.processing, to: car.processing)
        }
        // Two cars made one again: with what each has now, as when the driver did it (`renameCar`).
        var madeOne: UUID?
        if let renaming, renaming.madeOne, !renaming.isTakenBack,
            let source = Garage.car(named: renaming.old, in: now),
            let target = cars.firstIndex(where: { Garage.same($0.name, renaming.new) })
        {
            let own = Garage.car(named: renaming.new, in: now) ?? Car(name: renaming.new)
            cars[target].attributeMappings = own.attributeMappings.filled(from: source.attributeMappings)
            cars[target].processing = own.processing.filled(from: source.processing)
            madeOne = source.id
        }
        cars += now.filter { car in
            let old = own(car.id)
            return car.id != madeOne
                && (car.attributeMappings != old.attributeMappings || car.processing != old.processing)
                && !after.contains { $0.id == car.id } && Garage.car(named: car.name, in: after) == nil
        }
        return cars
    }
}

extension AttributeMappingTable {
    /// This table with the rows that differ between `old` and `new` made `new`'s, where they still are
    /// `old`'s; the rest are somebody else's and stay.
    func changing(_ old: AttributeMappingTable, to new: AttributeMappingTable) -> AttributeMappingTable {
        let changed = Set(old.rows.keys).union(new.rows.keys).filter { old[$0] != new[$0] && self[$0] == old[$0] }
        return setting(Dictionary(uniqueKeysWithValues: changed.map { ($0, new[$0]) }))
    }
}

/// The names of the Logbook's edits in Edit ▸ Undo (#454), read from what an edit changed — the
/// fields of a session or a day are written whole, so the field is found by comparing them.
public enum LogbookEditName {
    /// A clip's line-up with its session, set, nudged or taken away by hand (#928).
    public static let settingLineUp = "Line Up Clip"
    public static let nudgingLineUp = "Nudge Clip"
    public static let clearingLineUp = "Clear Line-Up"

    /// What an attribute is read from, for a session, a car or all sessions (#931).
    public static let changingMapping = "Change Attribute Mapping"

    public static func of(_ old: LogbookEntry, _ new: LogbookEntry) -> String {
        // Another logger taken off the session (#841).
        if let gone = old.furtherFiles.first(where: { file in
            !new.furtherFiles.contains { $0.contentHash == file.contentHash }
        }) {
            return removingFurtherFile(named: URL(fileURLWithPath: gone.path).lastPathComponent)
        }
        // What times its laps (#934). Timed another way there may be more of them or fewer, and that says
        // nothing of what the driver did to a lap.
        if old.lapTiming != new.lapTiming {
            let changed = parts(old, new)
            return changed.isEmpty ? timing(old.lapTiming, new.lapTiming) : changing(changed)
        }
        // A run's cones or its going off course (#552), the only change to its laps a driver makes.
        if old.laps.map(\.offCourse) != new.laps.map(\.offCourse) {
            let marked = zip(old.laps, new.laps).contains { !$0.offCourse && $1.offCourse }
            return marked ? "Mark Off Course" : "Mark Run Finished"
        }
        if old.laps.map(\.cones) != new.laps.map(\.cones) { return "Change Cones" }
        // A lap left out of the figures, or counted again (#554).
        if old.lapMarks != new.lapMarks { return lapMarking(old.laps, new.laps) }
        return changing(parts(old, new))
    }

    private static func changing(_ parts: [String]) -> String {
        parts.count == 1 ? "Change \(parts[0])" : "Change Session"
    }

    /// What of a session was changed, in words.
    private static func parts(_ old: LogbookEntry, _ new: LogbookEntry) -> [String] {
        var changed: [String] = []
        if old.car != new.car { changed.append("Car") }
        if old.driver != new.driver { changed.append("Driver") }
        if old.notes != new.notes { changed.append("Notes") }
        if old.conditions != new.conditions { changed.append(conditionsChange(old.conditions, new.conditions)) }
        if old.circuitID != new.circuitID || old.trackName != new.trackName { changed.append("Circuit") }
        if old.configuration != new.configuration { changed.append("Configuration") }
        if old.tags != new.tags { changed.append("Tags") }
        if old.trackDayID != new.trackDayID { changed.append("Track Day") }
        if old.ownMapping != new.ownMapping { changed.append("Attribute Mapping") }
        if old.ownProcessing != new.ownProcessing { changed.append("Processing") }
        return changed
    }

    /// "Leave Lap 7 Out", "Count Lap 7": what changed between the laps as they were and are.
    public static func lapMarking(_ old: [LogbookEntry.LapRecord], _ new: [LogbookEntry.LapRecord]) -> String {
        let before = Dictionary(old.map { ($0.number, $0.notCounted) }, uniquingKeysWith: { a, _ in a })
        guard let changed = new.first(where: { before[$0.number] != nil && before[$0.number] != $0.notCounted })
        else { return "Change Laps" }
        return changed.counts ? "Count Lap \(changed.number)" : "Leave Lap \(changed.number) Out"
    }

    public static func of(_ old: TrackDay, _ new: TrackDay) -> String {
        if old.clips != new.clips, old.clips.count == new.clips.count { return "Assign Clip" }
        var changed: [String] = []
        if old.car != new.car { changed.append("Car") }
        if old.driver != new.driver { changed.append("Driver") }
        if old.notes != new.notes { changed.append("Notes") }
        if old.conditions != new.conditions { changed.append(conditionsChange(old.conditions, new.conditions)) }
        if old.circuitKey != new.circuitKey { changed.append("Circuit") }
        if old.date != new.date { changed.append("Date") }
        if old.penaltyPerCone != new.penaltyPerCone { changed.append("Penalty per Cone") }
        return changed.count == 1 ? "Change \(changed[0])" : "Change Track Day"
    }

    /// "Setup" when only the setup sheet changed (#559), else "Conditions".
    static func conditionsChange(_ old: SessionConditions, _ new: SessionConditions) -> String {
        var sheetOnly = old
        sheetOnly.sheet = new.sheet
        sheetOnly.tyres = new.tyres
        return sheetOnly == new && old.sheet != new.sheet ? "Setup" : "Conditions"
    }

    /// "Remove Session", "Remove 3 Sessions".
    public static func removing(_ count: Int) -> String { count == 1 ? "Remove Session" : "Remove \(count) Sessions" }

    /// "Move Session", "Move 3 Sessions".
    public static func moving(_ count: Int) -> String { count == 1 ? "Move Session" : "Move \(count) Sessions" }
}
