import Foundation
import TelemetryKit

/// What an edit made of something, put on that thing as it is now (#1076).
///
/// A session and a day are each one file, and more writes them than the Logbook window: Coaching marks a corner, the
/// weather is looked up, a video notes that it was made. None of that is a step of the window's Undo. So taking an
/// edit back, or doing it again, writes what the edit changed and nothing else: a field that is the same before and
/// after the edit stays as it is now. One that both changed is the edit's.
struct EditSince<Root> {
    /// As it is now, with what has been put on it so far.
    var now: Root
    /// What the edit found, and what it left.
    let old: Root
    let new: Root

    /// The fields at `paths` as the edit left them, where it changed them.
    mutating func put<Value: Equatable>(_ paths: WritableKeyPath<Root, Value>...) {
        for path in paths where old[keyPath: path] != new[keyPath: path] { now[keyPath: path] = new[keyPath: path] }
    }

    /// The part at `path`, itself put field by field by `body`.
    mutating func put<Part>(_ path: WritableKeyPath<Root, Part>, _ body: (inout EditSince<Part>) -> Void) {
        var part = EditSince<Part>(now: now[keyPath: path], old: old[keyPath: path], new: new[keyPath: path])
        body(&part)
        now[keyPath: path] = part.now
    }

    /// The list at `path`, item by item, each known by its `key`: those the edit added or took out are, those added or
    /// taken out since stay so, and one that both have is put by `body`.
    ///
    /// `elsewhere` finds an item the edit brought here from another list, as it was there before the edit and as it is
    /// there now: what was written on it since comes with it.
    mutating func put<Item: Equatable, Key: Hashable>(
        _ path: WritableKeyPath<Root, [Item]>, by key: (Item) -> Key,
        elsewhere: (Item) -> (old: Item, now: Item)? = { _ in nil },
        each body: (inout EditSince<Item>) -> Void = { $0.now = $0.old == $0.new ? $0.now : $0.new }
    ) {
        let (before, after, current) = (old[keyPath: path], new[keyPath: path], now[keyPath: path])
        guard before != after else { return }
        func keyed(_ items: [Item]) -> [Key: Item] {
            Dictionary(items.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        }
        let (was, isNow, left) = (keyed(before), keyed(current), Set(after.map(key)))
        var items: [Item] = []
        for item in after {
            let found: (old: Item, now: Item)?
            switch (was[key(item)], isNow[key(item)]) {
            case (let old?, let now?): found = (old, now)
            // Taken out since.
            case (_?, nil): continue
            // Put there since as well.
            case (nil, let now?):
                items.append(now)
                continue
            case (nil, nil): found = elsewhere(item)
            }
            guard let found else {
                items.append(item)
                continue
            }
            var edit = EditSince<Item>(now: found.now, old: found.old, new: item)
            body(&edit)
            items.append(edit.now)
        }
        items += current.filter { was[key($0)] == nil && !left.contains(key($0)) }
        now[keyPath: path] = items
    }
}

// MARK: - A session

extension LogbookEntry {
    /// This session, as it is now, with what an edit made of it: from `old`, as the edit found it, to `new`.
    func taking(from old: LogbookEntry, to new: LogbookEntry) -> LogbookEntry {
        // Nothing was written since: as the edit left it, the date it was last changed too.
        guard self != old else { return new }
        var edit = EditSince(now: self, old: old, new: new)
        edit.put(\.circuitID, \.trackName, \.configuration)
        edit.put(\.date, \.dayDate, \.weatherLookedUp)
        edit.put(\.car, \.driver, \.notes)
        edit.put(\.trackDayID)
        edit.put(\.durationSeconds, \.penaltyPerCone)
        edit.put(\.measuresPerformance)
        edit.put(\.added)
        edit.put(\.tags, by: \.self)
        edit.put(\.projects, by: \.path)
        edit.put(\.exports, by: \.path)
        edit.put(\.conditions) { $0.putConditions() }
        edit.put(\.file) { $0.putFile() }
        edit.put(\.furtherFiles, by: \.contentHash, each: { $0.putFile() })
        var entry = edit.now
        entry.ownMapping = ownMapping.changing(old.ownMapping, to: new.ownMapping)
        entry.ownProcessing = ownProcessing.changing(old.ownProcessing, to: new.ownProcessing)
        entry.coaching = coaching(from: old, to: new)
        entry.takeReading(of: reading(from: old, to: new))
        // The course is found with the runs' lines: it goes with them.
        if entry.runLines != runLines || old.course != new.course { entry.course = new.course }
        // Coaching keeps laps by number, and those are of the laps there were (#934).
        if !entry.hasSameLaps(as: LapsRead(self)) {
            entry.takeCoachedLap(of: new)
        } else if !entry.hasSameLaps(as: LapsRead(new)) {
            entry.takeCoachedLap(of: self)
        }
        entry.applyPenalties()
        // Written on since the edit, it is no longer the session the edit found or left.
        if modified == old.modified { entry.modified = new.modified }
        return entry
    }

    private func coaching(from old: LogbookEntry, to new: LogbookEntry) -> CoachingSettings? {
        guard old.coaching != new.coaching else { return coaching }
        let nothing = CoachingSettings(dataInputID: InputID(id))
        var edit = EditSince(now: coaching ?? nothing, old: old.coaching ?? nothing, new: new.coaching ?? nothing)
        edit.put(\.dataInputID)
        edit.put(\.lap)
        edit.put(\.reference)
        edit.put(\.alignByPosition)
        // Marking the next corner may have cut into a mark this takes away: what was left of it goes too (#1081).
        let left = Set(edit.new.traffic.map(\.id))
        let taken = edit.old.traffic.filter { !left.contains($0.id) }
        edit.now.traffic.removeAll { span in !left.contains(span.id) && taken.contains { span.isLeftOver(from: $0) } }
        // A corner marked again since is as it was marked then.
        let since = edit.now.traffic.filter { !edit.old.traffic.contains($0) }
        edit.put(\.traffic, by: \.id)
        edit.now.traffic.removeAll { span in
            let middle = (span.start + span.end) / 2
            return !since.contains(span) && since.contains { $0.overlaps(middle, middle) }
        }
        edit.put(\.dismissedTraffic, by: \.self)
        edit.put(\.lapMarks, by: \.time)
        return new.coaching == nil && edit.now == nothing ? nil : edit.now
    }

    private mutating func takeCoachedLap(of other: LogbookEntry) {
        guard coaching != nil else { return }
        coaching?.lap = other.coaching?.lap
        coaching?.reference = other.coaching?.reference ?? .sessionBest
    }

    // MARK: What was read from its file

    /// Its laps, what is worked out from them and from the rest of the file, and what decides that: the laps left out
    /// and the lines they are timed by. Kept together, as they are of one reading.
    mutating func takeReading(of other: LogbookEntry) {
        self = takingFigures(from: other)
        laps = other.laps
        bestLap = other.bestLap
        bestLapNumber = other.bestLapNumber
        lapMeasurement = other.lapMeasurement
        lapMarks = other.lapMarks
        runLines = other.runLines
        coursePath = other.coursePath
    }

    /// The reading this session has once an edit from `old` to `new` is put on it: one of the three, with what the
    /// driver said of each lap put on it lap by lap.
    ///
    /// - An edit that had nothing to do with the laps leaves the reading there is now.
    /// - One that changed what is read, as an import of a newer copy of the session does, or left a lap out, has the
    ///   reading it left: also where some of it was read again since, which its own notes then have read again.
    /// - One that gave the session other laps has those, and a lap left out since, which was one of the others, is
    ///   not kept.
    private func reading(from old: LogbookEntry, to new: LogbookEntry) -> LogbookEntry {
        var read = old
        read.takeReading(of: new)
        guard read != old else {
            // Read again since for another car's mapping, say: the figures from before the edit are those of the one
            // that is back in force, and need no file.
            guard old.isReadAnotherWay(than: new), figuresMappingKey != new.figuresMappingKey,
                isTimed(as: LapsRead(old)), runLines == old.runLines, lapMarks == new.lapMarks,
                laps.map(\.penalty) == new.laps.map(\.penalty)
            else { return self }
            return new.notingTiming(of: self, since: old)
        }
        guard old.listsLaps(of: new) else { return new.notingTiming(of: self, since: old) }
        let marksLaps = old.lapMarks != new.lapMarks
        // Timed another way since, in a step of its own that is still there (#934): this edit was not of its laps, so
        // those it has now stay. A mark is of the laps there were, which come back with it.
        guard listsLaps(of: old) else { return marksLaps ? new.notingTiming(of: self, since: old) : self }

        // The same laps in all three. Split into other sectors since, they stay so: that is a step of its own too.
        let isSplitSince = lapTiming != old.lapTiming && laps.map(\.sectors) != old.laps.map(\.sectors)
        let isEdited = marksLaps || old.hasOtherFigures(than: new, read: read)
        let isSplitByEdit = old.lapTiming != new.lapTiming
        var entry = isEdited && (isSplitByEdit || !isSplitSince) ? new.notingTiming(of: self, since: old) : self
        let readWithout = entry.lapMarks
        entry.takeWhatWasSaid(ofLapsOf: self, from: old, to: new)
        if old.measuresPerformance != new.measuresPerformance {
            entry.performance = new.performance
            // From another mapping than the rest, as may be: then read again with them.
            entry.figuresMappingKey = new.figuresMappingKey
        }
        // Another lap was left out since, too: no reading there is has been made without both.
        if entry.lapMarks != readWithout { entry.readBestAgain() }
        return entry
    }

    /// Whether `other` has the laps this has, by their numbers and times, whatever sectors either is split into.
    private func listsLaps(of other: LogbookEntry) -> Bool {
        hasSameLaps(as: LapsRead(other)) && laps.map(\.number) == other.laps.map(\.number)
            && laps.map(\.seconds) == other.laps.map(\.seconds) && runLines == other.runLines
    }

    /// Whether an edit from this to `new` changed what is read from the file, `read` being this with the reading of
    /// `new`: more than what the driver says of a lap or a run, what a run's cones make of the best, and whether the
    /// starts and stops are measured.
    private func hasOtherFigures(than new: LogbookEntry, read: LogbookEntry) -> Bool {
        var read = read
        read.lapMarks = lapMarks
        for (index, lap) in laps.enumerated() where read.laps.indices.contains(index) {
            read.laps[index].cones = lap.cones
            read.laps[index].offCourse = lap.offCourse
            read.laps[index].notCounted = lap.notCounted
        }
        if isRuns { (read.bestLap, read.bestLapNumber) = (bestLap, bestLapNumber) }
        if measuresPerformance != new.measuresPerformance { read.performance = performance }
        return read != self
    }

    /// The laps left out, and a run's cones and off-courses, as they are on `now` with an edit from `old` to `new` put
    /// on them; the laps being the same in all of them.
    private mutating func takeWhatWasSaid(ofLapsOf now: LogbookEntry, from old: LogbookEntry, to new: LogbookEntry) {
        var edit = EditSince(now: now, old: old, new: new)
        edit.put(\.lapMarks, by: \.time)
        edit.put(
            \.laps, by: \.number,
            each: { lap in
                lap.put(\.cones)
                lap.put(\.offCourse)
                lap.put(\.notCounted)
            })
        lapMarks = edit.now.lapMarks
        let put = Dictionary(edit.now.laps.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        for index in laps.indices {
            guard let lap = put[laps[index].number] else { continue }
            laps[index].cones = lap.cones
            laps[index].offCourse = lap.offCourse
            laps[index].notCounted = lap.notCounted
        }
    }

    /// Whether something that decides how its file is read, and is not of its laps, is another on `other`.
    private func isReadAnotherWay(than other: LogbookEntry) -> Bool {
        car != other.car || ownMapping != other.ownMapping || ownProcessing != other.ownProcessing
            || circuitID != other.circuitID || configuration != other.configuration
    }

    /// This session as an edit left it, with what was only noted of the same laps since on `now` (#934).
    private func notingTiming(of now: LogbookEntry, since old: LogbookEntry) -> LogbookEntry {
        var entry = self
        // Noted since what timed laps an earlier build did not say it of: it still did. Not where this edit is what
        // timed them another way: taken back, all of that is.
        if old.lapTiming == lapTiming, lapTiming == nil, isTimed(as: LapsRead(now)) { entry.lapTiming = now.lapTiming }
        // Its circuit's line was tried since, and gave it no laps: it did, whatever is undone.
        if old.circuitLineTried == circuitLineTried { entry.circuitLineTried = now.circuitLineTried }
        return entry
    }

    /// The best of the laps that count, which their times say. The optimal and the rolling lap take the file, and may be
    /// of a lap now left out: there are none until it is read, rather than wrong ones, should it not be there. So are
    /// the corners and the grip's trace, which are the best lap's, where another is the best now. The rest is kept as
    /// from a reading that is never in force, which has the Logbook read them all again.
    private mutating func readBestAgain() {
        let best = laps.filter { $0.isComplete && $0.counts && $0.seconds != nil }
            .min { ($0.seconds ?? .infinity) < ($1.seconds ?? .infinity) }
        if best?.number != bestLapNumber {
            corners = []
            grip?.bestLap = nil
        }
        (bestLap, bestLapNumber) = (best?.seconds, best?.number)
        (optimalLap, optimalSources, fastestRollingLap) = (nil, [], nil)
        (figuresMappingKey, unreadMappingKey) = (Self.withOtherLapsLeftOut, nil)
    }

    /// The `figuresMappingKey` of figures read without other laps than those now left out.
    static let withOtherLapsLeftOut = "other laps left out"
}

extension LogbookEntry.LapRecord {
    /// What the driver said of it.
    fileprivate var penalty: [Int] { [cones, offCourse ? 1 : 0] }
}

extension EditSince<LogbookEntry.SourceFile> {
    /// Where it is, and not how it is lined up: `keepingLineUps(of:madeSince:)` goes by that.
    fileprivate mutating func putFile() {
        put(\.path, \.contentHash, \.importerID)
        put(\.bookmark)
        put(\.byteCount)
        now.lineUp = new.lineUp
    }
}

// MARK: - The conditions

extension EditSince<SessionConditions> {
    fileprivate mutating func putConditions() {
        // Which of these the weather record gave goes with the value it says it of.
        for kind in SessionConditions.LookedUp.allCases {
            let isEdited =
                switch kind {
                case .weather: old.weather != new.weather
                case .track: old.track != new.track
                case .air: old.ambientCelsius != new.ambientCelsius
                }
            guard isEdited || old.lookedUp.contains(kind) != new.lookedUp.contains(kind) else { continue }
            if new.lookedUp.contains(kind) { now.lookedUp.insert(kind) } else { now.lookedUp.remove(kind) }
        }
        put(\.weather)
        put(\.track)
        put(\.ambientCelsius)
        put(\.tyres, \.setup)
        put(\.sheet) { sheet in
            sheet.put(\.name, \.wing)
            for corners in [\SetupSheet.coldPressure, \.hotPressure, \.bled, \.camber] {
                sheet.put(corners) { $0.put(\.frontLeft, \.frontRight, \.rearLeft, \.rearRight) }
            }
            for axles in [\SetupSheet.rideHeight, \.bump, \.rebound] { sheet.put(axles) { $0.put(\.front, \.rear) } }
            sheet.put(\.antiRollBar) { $0.put(\.front, \.rear) }
            // A toe is in its unit: with another, both ends are the edit's.
            if sheet.old.toeUnit != sheet.new.toeUnit {
                (sheet.now.toe, sheet.now.toeUnit) = (sheet.new.toe, sheet.new.toeUnit)
            } else if sheet.now.toeUnit == sheet.old.toeUnit {
                sheet.put(\.toe) { $0.put(\.front, \.rear) }
            }
        }
    }
}

// MARK: - A day

extension Logbook {
    /// Writes the `after` side of the days of `change`. `moved` are the sessions it puts on another day, whose clips go
    /// with them: also one a session was given since, on the day it leaves.
    func writeDays(of change: LogbookChange, moved: [UUID: (from: UUID, to: UUID)]) throws {
        // Read before any is written: a clip may go from one to another.
        let current = change.days.keys.reduce(into: [UUID: TrackDay]()) { $0[$1] = day(id: $1) }
        let clipsNow = LogbookChange.clips(of: current.values)
        let clipsBefore = LogbookChange.clips(of: change.days.values.compactMap(\.before))
        var days: [UUID: TrackDay] = [:]
        for (id, pair) in change.days {
            guard let after = pair.after else { continue }
            guard let now = current[id], let before = pair.before else {
                days[id] = after
                continue
            }
            days[id] = now.taking(from: before, to: after, clips: clipsBefore, now: clipsNow)
        }
        let removed = change.days.filter { $0.value.after == nil }.map(\.key)
        var following: Set<UUID> = []
        for (session, way) in moved {
            guard var target = days[way.to] ?? day(id: way.to), !removed.contains(way.to),
                var source = days[way.from] ?? day(id: way.from)
            else { continue }
            let clips = source.clips.filter { $0.sessionID == session }
            guard !clips.isEmpty else { continue }
            source.clips.removeAll { $0.sessionID == session }
            target.clips += clips.filter { clip in !target.clips.contains { $0.id == clip.id } }
            days[way.to] = target
            if !removed.contains(way.from) { days[way.from] = source }
            following.formUnion([way.from, way.to])
        }
        // A day that takes a clip since is neither as the edit found it nor as it left it: its date is now.
        for (id, day) in days { try saveDay(day, keepingModified: !following.contains(id)) }
        for id in removed { try removeDay(id: id) }
    }
}

extension LogbookChange {
    /// The clips of some days, wherever each is.
    typealias Clips = [UUID: ClipRecord]

    static func clips(of days: some Sequence<TrackDay>) -> Clips {
        Dictionary(days.flatMap(\.clips).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension TrackDay {
    /// This day, as it is now, with what an edit made of it: from `old`, as the edit found it, to `new`. `before` and
    /// `current` are the clips of every day the edit changed, as it found them and as they are now: a clip that moves
    /// between two of them comes with what was written on it since.
    func taking(
        from old: TrackDay, to new: TrackDay, clips before: LogbookChange.Clips, now current: LogbookChange.Clips
    ) -> TrackDay {
        guard self != old || new.clips.contains(where: { before[$0.id] != current[$0.id] }) else { return new }
        var edit = EditSince(now: self, old: old, new: new)
        edit.put(\.date, \.added)
        edit.put(\.circuitID, \.trackName)
        edit.put(\.car, \.driver, \.notes)
        edit.put(\.penaltyPerCone)
        edit.put(\.tags, by: \.self)
        edit.put(\.conditions) { $0.putConditions() }
        edit.put(
            \.clips, by: \.id,
            elsewhere: { clip in before[clip.id].flatMap { old in current[clip.id].map { (old, $0) } } },
            each: { $0.putClip() })
        if modified == old.modified { edit.now.modified = new.modified }
        return edit.now
    }
}

extension EditSince<ClipRecord> {
    fileprivate mutating func putClip() {
        // Whose it is, by what, and where it lies against that session: of a session, and so of one another gave it.
        if old.sessionID != new.sessionID {
            (now.sessionID, now.matchedBy, now.lineUp) = (new.sessionID, new.matchedBy, new.lineUp)
        } else if now.sessionID == old.sessionID {
            put(\.matchedBy)
            put(\.lineUp)
        }
        put(\.path, \.fingerprint)
        put(\.bookmark)
        put(\.byteCount)
        put(\.chapterPaths)
        put(\.durationSeconds, \.recordedAtSeconds)
        put(\.recordedAt)
        put(\.clock)
        put(\.hasGPS)
    }
}

extension TrafficSpan {
    /// Whether this is what was left of `mark` once another stretch cut into it, which is a mark of its own
    /// (`[TrafficSpan].marking`): it lies within it, is of its kind and has one of its ends.
    fileprivate func isLeftOver(from mark: TrafficSpan) -> Bool {
        kind == mark.kind && mark.start <= start && end <= mark.end && (start == mark.start) != (end == mark.end)
    }
}
