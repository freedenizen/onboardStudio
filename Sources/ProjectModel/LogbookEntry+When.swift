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
    /// import's report, Trends and the Season — and it is the date the session's row and detail
    /// show (`shownWhen`, #790). `date`, the file's own date, is never changed.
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

    /// When the session's row and its detail say it was driven (#790): the date it counts on, at
    /// its own time of day when its file gave one. A day whose date was corrected shows that date
    /// on its sessions as the personal best and the visits count them, so one session never has
    /// two dates on one screen; a session whose file gave no time shows its day's date alone.
    /// `nil` only for a session on no day whose file gave no date.
    public var shownWhen: (date: Date, hasTime: Bool)? {
        countedDate.map { ($0, date != nil) }
    }

    /// What the sessions table's Date column sorts by (#790): the day the row is dated on, then the
    /// session's place on it — the order its number counts in (`sessionPlace`, #773). Sorted by the
    /// date a row shows, a day put together from files of several dates came out in their times of
    /// day, out of step with its numbers and with the pop-up beside its clips, which lists them by
    /// number (#693); a session whose file gave no time would have had no place in it at all.
    ///
    /// The same order as the Session column's, under a name of its own so the table tells which
    /// of the two columns it is sorted by.
    public var datePlace: SessionPlace? { sessionPlace }
}
