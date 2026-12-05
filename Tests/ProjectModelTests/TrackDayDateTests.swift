import Foundation
import Testing

@testable import ProjectModel

/// Correcting the date of a track day (#654).
@Suite("A track day's date (#654)")
struct TrackDayDateTests {
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/coaching-laps.csv")

    /// 2026-08-23 at 10:15 local time.
    static var morning: Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 8, day: 23, hour: 10, minute: 15))
            ?? .distantPast
    }

    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "logbook-\(UUID().uuidString)"))
    }

    func entry(hash: String, date: Date?, trackName: String) -> LogbookEntry {
        LogbookEntry(
            file: .init(path: Self.fixture.path, contentHash: hash, byteCount: 10, importerID: "racerender-csv"),
            trackName: trackName, date: date, car: "Miata", driver: "Me",
            laps: [.init(number: 1, seconds: 44.6, isComplete: true)], bestLap: 44.6, bestLapNumber: 1)
    }

    /// #654: a day's date can be corrected. Its sessions keep the dates their own files gave
    /// them; one with no date of its own is counted on the day's new date.
    @Test func aDaysDateCanBeCorrectedAndItsSessionsKeepTheirOwn() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var day = TrackDay(date: Self.morning, trackName: "Stadium", car: "Miata", driver: "Me")
        try logbook.saveDay(day)
        var dated = entry(hash: "dated", date: Self.morning, trackName: "Stadium")
        dated.trackDayID = day.id
        try logbook.save(dated)
        var undated = entry(hash: "undated", date: nil, trackName: "Stadium")
        undated.trackDayID = day.id
        try logbook.save(undated)

        let before = day
        let week = Self.morning.addingTimeInterval(7 * 86_400)
        day.date = TrackDay.startOfDay(week)
        #expect(LogbookEditName.of(before, day) == "Change Date")
        let carried = try logbook.updateDay(day)
        #expect(carried.isEmpty, "a date is the day's own: no session is rewritten for it")

        let kept = try #require(logbook.day(id: day.id))
        #expect(kept.date == TrackDay.startOfDay(week))
        #expect(kept.label.hasPrefix(week.formatted(date: .abbreviated, time: .omitted)))
        let entries = logbook.entries()
        #expect(entries.first { $0.id == dated.id }?.date == Self.morning, "its file's date stands")
        let floating = try #require(entries.first { $0.id == undated.id })
        #expect(floating.date == nil)
        #expect(floating.when == TrackDay.startOfDay(week), "with no date of its own it is counted on the day's")
    }

    // MARK: - One day, one visit (#754)

    static let gregorian = Calendar(identifier: .gregorian)

    /// `days` days and `hours` hours after `morning`.
    static func at(days: Int, hours: Double = 0) -> Date {
        morning.addingTimeInterval(Double(days) * 86_400 + hours * 3_600)
    }

    /// A session as `Logbook.entries()` reads it: on `day`, if any, with the day's date filled in.
    func session(
        _ hash: String, date: Date?, on day: TrackDay? = nil, best: Double = 44.6, trackName: String = "Stadium"
    ) -> LogbookEntry {
        var entry = entry(hash: hash, date: date, trackName: trackName)
        entry.bestLap = best
        entry.trackDayID = day?.id
        entry.dayDate = day?.date
        return entry
    }

    /// #754: a day whose date was corrected is still one visit, wherever days are counted. Its
    /// dated sessions keep their own dates and count on the day's, at their own time of day.
    @Test func aCorrectedDayIsOneVisit() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var day = TrackDay(date: Self.morning, trackName: "Stadium", car: "Miata", driver: "Me")
        try logbook.saveDay(day)
        let afternoon = Self.at(days: 0, hours: 4)
        for (hash, date) in [("first", Self.morning), ("second", afternoon), ("undated", nil)] {
            var made = entry(hash: hash, date: date, trackName: "Stadium")
            made.trackDayID = day.id
            try logbook.save(made)
        }
        day.date = TrackDay.startOfDay(Self.at(days: 7))
        #expect(try logbook.updateDay(day).isEmpty)

        let entries = logbook.entries()
        let key = try #require(entries.first.map(LogbookFilter.circuitKey(of:)))
        let first = try #require(entries.first { $0.file.contentHash == "first" })
        let second = try #require(entries.first { $0.file.contentHash == "second" })
        #expect(first.date == Self.morning, "the file's date is not changed")
        #expect(second.date == afternoon)
        #expect(first.when == Self.at(days: 7), "the day's new date at the session's own time of day")
        #expect(second.when == Self.at(days: 7, hours: 4))
        #expect(first.when < second.when, "the day's sessions keep their order")

        #expect(PersonalBests.trackDays(in: entries, circuitKey: key, calendar: Self.gregorian) == 1)
        let brief = CircuitBrief.make(entries: entries, circuitKey: key, calendar: Self.gregorian)
        #expect(brief.visits == 1)
        #expect(brief.lastVisit?.date == day.date)
        #expect(brief.lastVisit?.sessions == 3)
        let season = SeasonSummary.make(entries: entries, year: 2026)
        #expect(season.trackDays == 1)
        #expect(season.circuitBests.first?.visits == 1)
        let points = LogbookTrends.points(for: entries, circuitKey: key)
        #expect(Set(points.map { Self.gregorian.startOfDay(for: $0.date) }) == [day.date])
        #expect(TrendsChartLayout(dates: points.map(\.date), calendar: Self.gregorian).days.count == 1)
        let report = ImportProgress.make(added: Set(entries.map(\.id)), in: entries, calendar: Self.gregorian)
        let circuit = try #require(report.circuits.first)
        #expect(circuit.isFirstVisit, "the day's own sessions are not an earlier visit")
        #expect(circuit.previous == nil)
        #expect(circuit.sessions == 3)
    }

    /// #754: another day at the circuit is still a second visit, and a day moved past it becomes
    /// the last visit.
    @Test func aSecondDayIsStillASecondVisit() throws {
        let moved = TrackDay(date: Self.at(days: 7), trackName: "Stadium")
        let other = TrackDay(date: Self.at(days: 3), trackName: "Stadium")
        let entries = [
            session("moved", date: Self.morning, on: moved, best: 44.0),
            session("other", date: Self.at(days: 3, hours: 2), on: other, best: 45.0),
        ]
        let key = LogbookFilter.circuitKey(of: entries[0])
        #expect(PersonalBests.trackDays(in: entries, circuitKey: key, calendar: Self.gregorian) == 2)
        let brief = CircuitBrief.make(entries: entries, circuitKey: key, calendar: Self.gregorian)
        #expect(brief.visits == 2)
        #expect(brief.lastVisit?.date == moved.date, "the day moved after the other is the last visit")
        #expect(brief.lastVisit?.best == 44.0)
        #expect(LogbookTrends.points(for: entries, circuitKey: key).map(\.best) == [45.0, 44.0])

        let report = ImportProgress.make(added: [entries[0].id], in: entries, calendar: Self.gregorian)
        let circuit = try #require(report.circuits.first)
        #expect(!circuit.isFirstVisit)
        #expect(circuit.previous?.date == other.date)
        #expect(circuit.day == moved.date)
    }

    /// Nothing changes where no day's date was corrected: a session on the day of its own date,
    /// and a session on no day.
    @Test func aSessionOnItsOwnDayOrOnNoneCountsAsBefore() {
        let day = TrackDay(date: Self.morning, trackName: "Stadium")
        let onItsDay = session("on", date: Self.morning, on: day)
        #expect(onItsDay.when == Self.morning)
        #expect(onItsDay.countedDate == Self.morning)
        let lateOnItsDay = session("late", date: Self.at(days: 0, hours: 13.5), on: day)
        #expect(lateOnItsDay.when == Self.at(days: 0, hours: 13.5))

        let alone = session("alone", date: Self.at(days: 2), on: nil)
        #expect(alone.when == Self.at(days: 2))
        #expect(alone.year == 2026)
        var neither = session("neither", date: nil, on: nil)
        neither.added = Self.at(days: 30)
        #expect(neither.countedDate == nil)
        #expect(neither.when == Self.at(days: 30))
        #expect(neither.year == nil)
    }

    /// A session driven past midnight on a day dated the evening before counts on that day: one
    /// visit.
    @Test func aSessionPastMidnightCountsOnItsDay() {
        let day = TrackDay(date: Self.morning, trackName: "Stadium")
        let evening = session("evening", date: Self.at(days: 0, hours: 10), on: day)
        let night = session("night", date: Self.at(days: 1, hours: -9.5), on: day)
        #expect(Self.gregorian.startOfDay(for: night.when) == day.date)
        let key = LogbookFilter.circuitKey(of: evening)
        #expect(PersonalBests.trackDays(in: [evening, night], circuitKey: key, calendar: Self.gregorian) == 1)
    }

    /// #754: the year and the order of personal bests follow the day across a new year.
    @Test func aDayMovedIntoTheNewYearCountsInIt() throws {
        let eve = try #require(
            Self.gregorian.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 14)))
        let newYear = try #require(Self.gregorian.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 11)))
        let moved = TrackDay(date: eve.addingTimeInterval(2 * 86_400), trackName: "Stadium")
        let quick = session("quick", date: eve, on: moved, best: 44.0)
        let slow = session("slow", date: newYear, on: nil, best: 45.0)
        #expect(quick.date == eve)
        #expect(quick.year == 2027)
        #expect(SeasonSummary.years(in: [quick, slow]) == [2027])
        #expect(SeasonSummary.make(entries: [quick, slow], year: 2027).trackDays == 2)
        #expect(
            PersonalBests.badges(in: [quick, slow]) == [slow.id: .former, quick.id: .current],
            "the slower session came first, on New Year's Day")

        var unplaced = session("unplaced", date: nil, on: nil, best: 43.0)
        unplaced.added = eve
        #expect(
            PersonalBests.badges(in: [quick, slow, unplaced])[unplaced.id] == .current,
            "a session with no date and no day is still taken last")
    }

    /// #754: the personal best's date is the day it was set on, so a corrected day's card does not
    /// show two dates for one visit.
    @Test func aPersonalBestOnACorrectedDayIsDatedOnTheDay() throws {
        let moved = TrackDay(date: Self.at(days: 7), trackName: "Stadium")
        let afternoon = Self.at(days: 0, hours: 4)
        let quick = session("quick", date: afternoon, on: moved, best: 44.0)
        let slow = session("slow", date: Self.morning, on: moved, best: 45.0)
        let key = LogbookFilter.circuitKey(of: quick)
        let best = try #require(PersonalBests.best(in: [quick, slow], circuitKey: key))
        #expect(best.entryID == quick.id)
        #expect(best.date == Self.at(days: 7, hours: 4), "the day's new date at the session's own time of day")
        #expect(quick.date == afternoon, "the session's own date stands")
        let brief = CircuitBrief.make(entries: [quick, slow], circuitKey: key, calendar: Self.gregorian)
        let bestDate = try #require(brief.personalBest?.date)
        let lastVisit = try #require(brief.lastVisit?.date)
        #expect(Self.gregorian.isDate(bestDate, inSameDayAs: lastVisit))
        #expect(SeasonSummary.make(entries: [quick, slow], year: 2026).circuitBests.first?.date == best.date)
        #expect(
            PersonalBests.detailKeys(in: [quick, slow], circuitKey: key, car: nil)["pbDate"]
                == Self.at(days: 7).formatted(date: .abbreviated, time: .omitted))
    }

    /// Where no day's date was corrected the personal best's date is the session's own, exactly,
    /// and a best whose file gave no date still has none.
    @Test func aPersonalBestsDateIsAsBeforeWhereNoDayMoved() throws {
        let day = TrackDay(date: Self.morning, trackName: "Stadium")
        let onItsDay = session("on", date: Self.at(days: 0, hours: 2), on: day, best: 44.0)
        let key = LogbookFilter.circuitKey(of: onItsDay)
        #expect(PersonalBests.best(in: [onItsDay], circuitKey: key)?.date == onItsDay.date)
        let alone = session("alone", date: Self.at(days: 2), on: nil, best: 44.0)
        #expect(PersonalBests.best(in: [alone], circuitKey: key)?.date == alone.date)

        let moved = TrackDay(date: Self.at(days: 7), trackName: "Stadium")
        let undated = session("undated", date: nil, on: moved, best: 43.0)
        let best = try #require(PersonalBests.best(in: [onItsDay, undated], circuitKey: key))
        #expect(best.entryID == undated.id)
        #expect(best.date == nil, "no date where the file gave none, as before")
        #expect(PersonalBests.detailKeys(in: [onItsDay, undated], circuitKey: key, car: nil)["pbDate"] == nil)
    }

    // MARK: - One date on one screen (#790)

    /// R39-03: a corrected day's sessions show its date — at their own time of day — on their rows
    /// and in their detail, the date their personal best is dated on, so one session never has two
    /// dates on one screen. Their files' dates are not changed.
    @Test func aCorrectedDaysSessionsShowItsDateAtTheirOwnTime() throws {
        let moved = TrackDay(date: Self.at(days: 7), trackName: "Stadium")
        let afternoon = Self.at(days: 0, hours: 4)
        let dated = session("dated", date: afternoon, on: moved, best: 44.0)
        let shown = try #require(dated.shownWhen)
        #expect(shown.date == Self.at(days: 7, hours: 4) && shown.hasTime)
        #expect(dated.date == afternoon, "the file's own date stands")
        let key = LogbookFilter.circuitKey(of: dated)
        #expect(PersonalBests.best(in: [dated], circuitKey: key)?.date == shown.date, "the same date as its best")

        // With no time of its own: the day's date, and no time.
        let undated = session("undated", date: nil, on: moved, best: 45.0)
        let day = try #require(undated.shownWhen)
        #expect(day.date == moved.date, "\(day.date) \(moved.date)")
        #expect(!day.hasTime)
    }

    /// The Date column's order, newest first (#790): the session driven last leads, the undated
    /// stand at the foot (#693), and a day put together from files of several dates is in the
    /// order its numbers count — the pop-up beside its clips — not in its rows' times of day.
    @Test func theDateColumnPutsTheLastDrivenFirstAndADayAsItIsNumbered() {
        let today = TrackDay(date: Self.at(days: 400), trackName: "Stadium")
        // Driven at 14:15, and a year later at 10:15: by the time of day alone, the earlier is first.
        let early = session("early", date: Self.at(days: 0, hours: 4), on: today)
        let late = session("late", date: Self.at(days: 365), on: today)
        let undated = session("undated", date: nil, on: today)
        let earlier = TrackDay(date: Self.at(days: 300), trackName: "Stadium")
        let before = session("before", date: Self.at(days: 300), on: earlier)
        // Another circuit on the same date as `earlier`, driven later that day.
        let sameDate = TrackDay(date: Self.at(days: 300), trackName: "Elsewhere")
        let after = session("after", date: Self.at(days: 300, hours: 3), on: sameDate, trackName: "Elsewhere")
        let all = [before, undated, after, early, late]
        let numbers = LogbookEntry.sessionNumbers(in: all)
        #expect(numbers[undated.id] == 1 && numbers[early.id] == 2 && numbers[late.id] == 3)
        let newestFirst = all.sorted(using: KeyPathComparator(\LogbookEntry.dateOrder, order: .reverse))
        #expect(newestFirst.map(\.id) == [late, early, after, before, undated].map(\.id))
        #expect(
            (early.shownWhen?.date ?? .distantPast) > (late.shownWhen?.date ?? .distantPast),
            "the rows' times of day alone would have put them the other way")
        // On a day of one date the order is the shown date and time, exactly.
        let ordinary = [before, after].sorted(using: KeyPathComparator(\LogbookEntry.dateOrder, order: .reverse))
        #expect(
            ordinary.map(\.id)
                == [before, after].sorted {
                    ($0.shownWhen?.date ?? .distantPast) > ($1.shownWhen?.date ?? .distantPast)
                }.map(\.id))
    }

    /// Where no day's date was corrected a row shows what it always did: the session's own date
    /// and time; and nothing at all for a session on no day whose file gave no date.
    @Test func aSessionOnItsOwnDayOrOnNoneShowsItsOwnDate() throws {
        let day = TrackDay(date: Self.morning, trackName: "Stadium")
        let onItsDay = session("on", date: Self.at(days: 0, hours: 2), on: day, best: 44.0)
        #expect(onItsDay.shownWhen?.date == onItsDay.date && onItsDay.shownWhen?.hasTime == true)
        let alone = session("alone", date: Self.at(days: 2), on: nil, best: 44.0)
        #expect(alone.shownWhen?.date == alone.date && alone.shownWhen?.hasTime == true)
        #expect(session("nowhere", date: nil, on: nil, best: 44.0).shownWhen == nil)
    }

    /// The logbook reads each session with its day's date, so a day corrected in the header is
    /// what its sessions' rows show when the logbook is read again.
    @Test func aDayCorrectedInTheLogbookIsTheDateItsSessionsShow() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var day = TrackDay(date: Self.morning, trackName: "Stadium", car: "Miata", driver: "Me")
        try logbook.saveDay(day)
        var dated = entry(hash: "dated", date: Self.morning, trackName: "Stadium")
        dated.trackDayID = day.id
        try logbook.save(dated)
        day.date = TrackDay.startOfDay(Self.at(days: 7))
        _ = try logbook.updateDay(day)
        let read = try #require(logbook.entries().first { $0.id == dated.id })
        #expect(read.shownWhen?.date == Self.morning.addingTimeInterval(7 * 86_400))
        #expect(read.date == Self.morning)
    }
}
