import Foundation

extension LogbookEntry {
    /// The year the session was driven, for grouping: the year of the date it counts on
    /// (`countedDate`); `nil` when that is not known.
    public var year: Int? {
        countedDate.map { Calendar(identifier: .gregorian).component(.year, from: $0) }
    }

    /// When the session was driven, for counting visits and putting sessions in order (#656): the
    /// date it counts on (`countedDate`); else — on no day, as an entry not read from a logbook
    /// is — the day it was added. A clip with no clock, added with a day's files, used to count as
    /// a second visit to the circuit on the day of the import.
    public var when: Date { countedDate ?? added }

    /// The date the session counts on (#754): a session on a track day is counted on that day's
    /// date, so one day is one visit wherever days are counted — visits, the circuit's card, the
    /// import's report, Trends and the Season. `date`, the file's own date, is never changed, and
    /// is what the session's row shows.
    ///
    /// - On a day, with a date of its own on the same calendar day: that date, exactly. Every
    ///   logbook before a day's date could be corrected (#654) has only these, and counts as it did.
    /// - On a day, with a date of its own on another calendar day — the day's date was corrected:
    ///   the day's date at the session's own time of day, so the day's sessions keep their order.
    /// - On a day, with no date of its own: the day's date.
    /// - On no day: its own date, or `nil`.
    ///
    /// A session driven past midnight on a day dated the evening before counts on that day — one
    /// visit, which is right — and, by its time of day, comes before the evening's sessions. Only
    /// a session moved there by hand is on such a day: an import puts it on the day its own date
    /// is. Keeping its order would need the day's other sessions, which an entry does not know.
    public var countedDate: Date? {
        guard let dayDate else { return date }
        guard let date else { return dayDate }
        let calendar = Calendar(identifier: .gregorian)
        if calendar.isDate(date, inSameDayAs: dayDate) { return date }
        var moved = calendar.dateComponents([.year, .month, .day], from: dayDate)
        let time = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        moved.hour = time.hour
        moved.minute = time.minute
        moved.second = time.second
        moved.nanosecond = time.nanosecond
        // A time of day the day's date does not have, as across a change of the clocks, is the day.
        guard let counted = calendar.date(from: moved), calendar.isDate(counted, inSameDayAs: dayDate) else {
            return dayDate
        }
        return counted
    }
}
