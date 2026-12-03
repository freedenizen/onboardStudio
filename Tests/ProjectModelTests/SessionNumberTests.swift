import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

@Suite("A session's number on its day (#773)")
struct SessionNumberTests {
    static func date(_ day: Int, hour: Int, minute: Int = 0) -> Date {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    static func entry(
        _ name: String, on day: TrackDay?, at date: Date?, added: Date = Date(timeIntervalSinceReferenceDate: 0)
    ) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/d/\(name).csv", contentHash: name, byteCount: 1, importerID: "x"), date: date,
            trackDayID: day?.id, added: added)
        entry.dayDate = day?.date
        return entry
    }

    @Test func aDaysSessionsAreNumberedEarliestFirstWhateverOrderTheyComeIn() {
        let day = TrackDay(date: Self.date(20, hour: 0))
        let morning = Self.entry("morning", on: day, at: Self.date(20, hour: 9))
        let noon = Self.entry("noon", on: day, at: Self.date(20, hour: 12, minute: 4))
        let evening = Self.entry("evening", on: day, at: Self.date(20, hour: 16))
        // Newest first, as the logbook reads them.
        let numbers = LogbookEntry.sessionNumbers(in: [evening, noon, morning])
        #expect(numbers == [morning.id: 1, noon.id: 2, evening.id: 3])
    }

    @Test func eachDayCountsFromOneAndSortingKeepsTheDaysApart() {
        let first = TrackDay(date: Self.date(20, hour: 0))
        let second = TrackDay(date: Self.date(21, hour: 0))
        let a1 = Self.entry("a1", on: first, at: Self.date(20, hour: 9))
        let a2 = Self.entry("a2", on: first, at: Self.date(20, hour: 14))
        let b1 = Self.entry("b1", on: second, at: Self.date(21, hour: 8))
        let b2 = Self.entry("b2", on: second, at: Self.date(21, hour: 10))
        let entries = [b2, a2, b1, a1]
        let numbers = LogbookEntry.sessionNumbers(in: entries)
        #expect(numbers == [a1.id: 1, a2.id: 2, b1.id: 1, b2.id: 2])
        // By day, then number: never 1, 1, 2, 2.
        #expect(entries.compactMap(\.sessionPlace).sorted().map(\.entryID) == [a1.id, a2.id, b1.id, b2.id])
    }

    @Test func twoDaysOnOneDateAreNumberedApart() {
        let morning = TrackDay(date: Self.date(20, hour: 0), trackName: "North")
        let afternoon = TrackDay(date: Self.date(20, hour: 0), trackName: "South")
        let north = Self.entry("north", on: morning, at: Self.date(20, hour: 9))
        let south = Self.entry("south", on: afternoon, at: Self.date(20, hour: 15))
        #expect(LogbookEntry.sessionNumbers(in: [north, south]) == [north.id: 1, south.id: 1])
        #expect(north.sessionPlace?.dayID != south.sessionPlace?.dayID)
    }

    /// A session whose file gives no time comes first on its day, as the table's Date column puts
    /// it; several such, in the order they were added.
    @Test func sessionsWithNoTimeComeFirstInTheOrderTheyWereAdded() {
        let day = TrackDay(date: Self.date(20, hour: 0))
        let timed = Self.entry("timed", on: day, at: Self.date(20, hour: 9))
        let later = Self.entry("later", on: day, at: nil, added: Date(timeIntervalSinceReferenceDate: 200))
        let sooner = Self.entry("sooner", on: day, at: nil, added: Date(timeIntervalSinceReferenceDate: 100))
        let numbers = LogbookEntry.sessionNumbers(in: [timed, later, sooner])
        #expect(numbers == [sooner.id: 1, later.id: 2, timed.id: 3])
    }

    /// On a day sessions were moved to from other dates, or whose date was corrected, they are
    /// numbered by their own dates, as the Date column sorts them — not by their times of day.
    @Test func sessionsFromOtherDatesAreNumberedByTheirOwnDates() {
        let day = TrackDay(date: Self.date(22, hour: 0))
        let morningAfter = Self.entry("morningAfter", on: day, at: Self.date(21, hour: 9))
        let afternoon = Self.entry("afternoon", on: day, at: Self.date(20, hour: 15))
        #expect(LogbookEntry.sessionNumbers(in: [morningAfter, afternoon]) == [afternoon.id: 1, morningAfter.id: 2])
    }

    @Test func aSessionOnNoDayHasNoNumber() {
        let day = TrackDay(date: Self.date(20, hour: 0))
        let onDay = Self.entry("on", on: day, at: Self.date(20, hour: 9))
        let loose = Self.entry("loose", on: nil, at: Self.date(20, hour: 8))
        let numbers = LogbookEntry.sessionNumbers(in: [onDay, loose])
        #expect(numbers == [onDay.id: 1])
        #expect(loose.sessionPlace == nil)
    }

    /// Every session counts, whatever its laps: one whose laps were all left out (#554) keeps its
    /// place.
    @Test func aSessionWhoseLapsWereLeftOutKeepsItsNumber() {
        let day = TrackDay(date: Self.date(20, hour: 0))
        var spoiled = Self.entry("spoiled", on: day, at: Self.date(20, hour: 9))
        spoiled.laps = [.init(number: 1, seconds: 100, isComplete: true, notCounted: .traffic)]
        let clean = Self.entry("clean", on: day, at: Self.date(20, hour: 11))
        #expect(LogbookEntry.sessionNumbers(in: [clean, spoiled]) == [spoiled.id: 1, clean.id: 2])
    }

    /// Nothing is kept: a session moved to another day or removed leaves its old day numbered
    /// without it, and takes its place among the new day's.
    @Test func theNumbersFollowAMoveAndARemoval() throws {
        let logbook = Logbook(
            directory: FileManager.default.temporaryDirectory.appending(path: "numbers-\(UUID().uuidString)"))
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let saturday = TrackDay(date: Self.date(20, hour: 0))
        let sunday = TrackDay(date: Self.date(21, hour: 0))
        try logbook.saveDay(saturday)
        try logbook.saveDay(sunday)
        let first = Self.entry("first", on: saturday, at: Self.date(20, hour: 9))
        let second = Self.entry("second", on: saturday, at: Self.date(20, hour: 11))
        let third = Self.entry("third", on: saturday, at: Self.date(20, hour: 14))
        let sundays = Self.entry("sundays", on: sunday, at: Self.date(21, hour: 12))
        for entry in [first, second, third, sundays] { try logbook.save(entry) }
        #expect(
            LogbookEntry.sessionNumbers(in: logbook.entries())
                == [first.id: 1, second.id: 2, third.id: 3, sundays.id: 1])

        // Filed on the wrong day: Saturday closes up, and on Sunday it comes first by its time of day.
        try logbook.move([second.id], toDay: sunday.id)
        #expect(
            LogbookEntry.sessionNumbers(in: logbook.entries())
                == [first.id: 1, third.id: 2, second.id: 1, sundays.id: 2])

        try logbook.remove(id: first.id)
        #expect(LogbookEntry.sessionNumbers(in: logbook.entries()) == [third.id: 1, second.id: 1, sundays.id: 2])
    }
}
