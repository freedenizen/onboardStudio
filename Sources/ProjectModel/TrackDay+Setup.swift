import Foundation

/// A setup written on a track day after its sessions were brought in (#840). A session filed onto
/// a day starts with the day's conditions, but one already there kept what it had — usually
/// nothing — so a driver who brings the day in first and notes the pressures after had every
/// session reading *Not noted*, and Trends had no setup to compare by. The day's setup sheet offers
/// to note it on those sessions as well, when it is saved. Nothing follows the day afterwards: a
/// session keeps what was written for it.
extension SessionConditions {
    /// The setup of `other` — its tyres and its sheet, what the setup sheet writes — and nothing
    /// else: the weather, the surface, the air and the changes typed are each session's own.
    public mutating func takeSetup(from other: SessionConditions) {
        tyres = other.tyres
        sheet = other.sheet
    }

    /// Whether there is a setup here to note on other sessions: tyres, a setup's name or any value
    /// of the sheet. The day's sheet offers to note it only then, and `noteSetup(of:)` writes only
    /// then, so the offer never promises a write that cannot happen.
    public var hasSetupToNote: Bool { !hasNoSetup }
}

extension Logbook {
    /// Of `entries`, the sessions on `day` the day's setup may be noted on: those with no setup
    /// noted — no tyres and an empty sheet, the test a car's usual setup is given by (#559), so a
    /// session that started with it has one — and not in another car than the day's.
    public static func sessionsWithNoSetup(on day: TrackDay, in entries: [LogbookEntry]) -> [LogbookEntry] {
        entries.filter { entry in
            entry.trackDayID == day.id && entry.conditions.hasNoSetup
                && (entry.car.trimmingCharacters(in: .whitespaces).isEmpty
                    || day.car.trimmingCharacters(in: .whitespaces).isEmpty || Garage.same(entry.car, day.car))
        }
    }

    /// Notes the setup of `day` on each of its sessions with none (`sessionsWithNoSetup`), and
    /// returns them as written. A session with a setup of its own is not touched, and nothing is
    /// written when the day has no setup either.
    @discardableResult
    public func noteSetup(of day: TrackDay) throws -> [LogbookEntry] {
        guard day.conditions.hasSetupToNote else { return [] }
        var written: [LogbookEntry] = []
        for var entry in Self.sessionsWithNoSetup(on: day, in: entries()) {
            entry.conditions.takeSetup(from: day.conditions)
            try save(entry)
            written.append(entry)
        }
        return written
    }
}

extension LogbookEditName {
    /// "Note Setup on Session", "Note Setup on 3 Sessions": the day's setup put on its sessions
    /// with none, when the day's own setup did not change (#840).
    public static func notingSetup(_ count: Int) -> String {
        count == 1 ? "Note Setup on Session" : "Note Setup on \(count) Sessions"
    }
}
