import Foundation

/// Where a session stands among its track day's (#773): the day, then the session's place on it.
/// Sorting by it keeps each day's sessions together, earliest first, with the days in date order,
/// so a table of several days never interleaves one day's first session with another's.
public struct SessionPlace: Comparable, Hashable, Sendable {
    /// The day's date, then the day itself: two days on one date stay apart.
    public let dayDate: Date
    public let dayID: UUID
    /// A session with no time of its own comes first on its day, in the order it was added; then
    /// the timed ones by their own date and time — the order the table's Date column puts them in.
    let hasTime: Bool
    let began: Date?
    let added: Date
    let entryID: UUID

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.dayDate != rhs.dayDate { return lhs.dayDate < rhs.dayDate }
        if lhs.dayID != rhs.dayID { return lhs.dayID.uuidString < rhs.dayID.uuidString }
        if lhs.hasTime != rhs.hasTime { return !lhs.hasTime }
        if let a = lhs.began, let b = rhs.began, a != b { return a < b }
        if lhs.added != rhs.added { return lhs.added < rhs.added }
        return lhs.entryID.uuidString < rhs.entryID.uuidString
    }
}

extension LogbookEntry {
    /// Its place among its day's sessions; `nil` on no day. Timed by its own date, as its row
    /// shows it, not the date it counts on (`countedDate`): on a day sessions were moved to by hand
    /// from other dates, the numbers follow the Date column, and a session driven past midnight
    /// comes after the evening's.
    public var sessionPlace: SessionPlace? {
        guard let trackDayID else { return nil }
        return SessionPlace(
            dayDate: dayDate ?? .distantPast, dayID: trackDayID, hasTime: date != nil, began: date, added: added,
            entryID: id)
    }

    /// Each session's number on its track day (#773): 1 for the earliest, then 2, 3… — the
    /// Logbook's Session column and the pop-up beside a day's clips. A session on no day has none.
    ///
    /// Counted afresh from `entries` as they are: a session moved to another day, or taken out of
    /// the logbook, leaves the numbers of the day it left closed up and takes its place among the
    /// new day's. Every session on the day counts, whatever its laps: one whose laps were all left
    /// out (#554) keeps its number. Nothing is stored, so `entries` must hold every session of the
    /// days to be numbered, not only those a search shows.
    public static func sessionNumbers(in entries: [LogbookEntry]) -> [UUID: Int] {
        let placed = entries.compactMap { entry in entry.sessionPlace.map { (id: entry.id, place: $0) } }
        var numbers: [UUID: Int] = [:]
        for day in Dictionary(grouping: placed, by: \.place.dayID).values {
            for (index, session) in day.sorted(by: { $0.place < $1.place }).enumerated() {
                numbers[session.id] = index + 1
            }
        }
        return numbers
    }
}
