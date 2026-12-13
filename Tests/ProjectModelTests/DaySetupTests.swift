import Foundation
import Testing

@testable import ProjectModel

/// #840: a setup written on a track day after its sessions were brought in, noted on those with
/// none when the day's setup sheet is saved with the box ticked.
@Suite("A day's setup noted on its sessions (#840)")
struct DaySetupTests {
    static let psi = SetupUnits(pressure: .psi, length: .inches)

    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "day-setup-\(UUID().uuidString)"))
    }

    /// Tyres and four cold pressures, called `name`.
    static func setup(_ name: String, tyres: String = "RE-71RS", cold: Double) -> SessionConditions {
        var conditions = SessionConditions(tyres: tyres)
        conditions.sheet.name = name
        for corner in SetupItem.Corner.allCases {
            SetupItem.coldPressure(corner).set(SetupItem.format(cold, 1), in: &conditions.sheet, units: Self.psi)
        }
        return conditions
    }

    static func entry(_ hash: String, day: TrackDay, car: String = "Miata") -> LogbookEntry {
        LogbookCorrectionsTests.entry(hash, day: day, car: car)
    }

    /// A day, its sessions with no setup, and its session with a setup of its own.
    struct Day {
        var day: TrackDay
        var bare: [LogbookEntry]
        var own: LogbookEntry
    }

    /// A day of three sessions brought in before anything was noted, one of which has a setup of
    /// its own; then the day's setup written, as a driver does after the day.
    func dayWithSessions(_ logbook: Logbook) throws -> Day {
        var day = TrackDay(date: LogbookCorrectionsTests.date(9, 20), trackName: "Stadium", car: "Miata")
        try logbook.saveDay(day)
        let bare = [Self.entry("a", day: day), Self.entry("b", day: day)]
        var own = Self.entry("c", day: day)
        own.conditions = Self.setup("Soft rear", tyres: "Hoosier", cold: 26)
        for entry in bare + [own] { try logbook.save(entry) }
        day.conditions = Self.setup("Base", cold: 30)
        day.conditions.weather = .sunny
        day.conditions.ambientCelsius = 24
        return Day(day: day, bare: bare, own: own)
    }

    @Test func theSessionsWithNoSetupTakeTheDaysAndOneWithItsOwnKeepsIt() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let made = try dayWithSessions(logbook)
        let (day, bare, own) = (made.day, made.bare, made.own)

        try logbook.updateDay(day)
        let written = try logbook.noteSetup(of: day)

        #expect(Set(written.map(\.id)) == Set(bare.map(\.id)))
        for entry in bare {
            let saved = try #require(logbook.entry(id: entry.id))
            #expect(saved.conditions.sheet == day.conditions.sheet)
            #expect(saved.conditions.tyres == "RE-71RS")
            // Only the setup: the weather and the air are each session's own.
            #expect(saved.conditions.weather == nil)
            #expect(saved.conditions.ambientCelsius == nil)
        }
        #expect(logbook.entry(id: own.id)?.conditions == own.conditions)
    }

    @Test func theCountIsOfTheDaysSessionsWithNoSetupInItsCar() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let made = try dayWithSessions(logbook)
        let (day, bare) = (made.day, made.bare)
        // Another day's session, one in another car, and one that started with its car's usual
        // setup (#559) are none of them counted.
        let other = TrackDay(date: LogbookCorrectionsTests.date(9, 21), trackName: "Stadium", car: "Miata")
        try logbook.save(Self.entry("d", day: other))
        try logbook.save(Self.entry("e", day: day, car: "Civic"))
        let usual = SavedSetup(name: "Usual", tyres: "RE-71RS", sheet: Self.setup("Usual", cold: 31).sheet)
        try logbook.saveCars([Car(name: "Miata", setups: [usual], startingSetupID: usual.id)])
        var started = Self.entry("f", day: day)
        logbook.applyStartingSetup(to: &started.conditions, car: started.car)
        #expect(!started.conditions.hasNoSetup)
        try logbook.save(started)
        // A session in no car is the day's.
        let noCar = Self.entry("g", day: day, car: "")
        try logbook.save(noCar)

        let counted = Logbook.sessionsWithNoSetup(on: day, in: logbook.entries())
        #expect(Set(counted.map(\.id)) == Set(bare.map(\.id) + [noCar.id]))
    }

    @Test func aDayWithNoSetupWritesNothing() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let made = try dayWithSessions(logbook)
        var day = made.day
        let bare = made.bare
        day.conditions = SessionConditions(weather: .rain)
        #expect(try logbook.noteSetup(of: day).isEmpty)
        #expect(logbook.entry(id: bare[0].id)?.conditions.isEmpty == true)
    }

    @Test func oneUndoTakesBackTheDayAndEverySessionAndRedoPutsThemOnAgain() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let made = try dayWithSessions(logbook)
        let (day, bare, own) = (made.day, made.bare, made.own)
        let before = logbook.snapshot()

        // As the Logbook window's edit does it: the day and its sessions in one step.
        try logbook.updateDay(day)
        try logbook.noteSetup(of: day)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        #expect(change.days.keys.sorted() == [day.id])
        #expect(Set(change.entries.keys) == Set(bare.map(\.id)))

        try logbook.apply(change.reversed)
        #expect(logbook.day(id: day.id)?.conditions.isEmpty == true)
        for entry in bare { #expect(logbook.entry(id: entry.id)?.conditions.isEmpty == true) }
        #expect(logbook.entry(id: own.id)?.conditions == own.conditions)

        try logbook.apply(change)
        #expect(logbook.day(id: day.id)?.conditions.sheet == day.conditions.sheet)
        for entry in bare { #expect(logbook.entry(id: entry.id)?.conditions.sheet == day.conditions.sheet) }
    }

    @Test func afterwardsTrendsCanCompareTheDaysBySetup() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        // Two days brought in, then each day's setup written.
        var first = TrackDay(date: LogbookCorrectionsTests.date(9, 20), trackName: "Stadium", car: "Miata")
        var second = TrackDay(date: LogbookCorrectionsTests.date(9, 27), trackName: "Stadium", car: "Miata")
        for day in [first, second] { try logbook.saveDay(day) }
        for (hash, day) in [("a", first), ("b", first), ("c", second), ("d", second)] {
            try logbook.save(Self.entry(hash, day: day))
        }
        #expect(!SetupComparison.splits(in: logbook.entries()).contains(.setup))

        first.conditions = Self.setup("Base", cold: 30)
        second.conditions = Self.setup("Soft", cold: 28)
        for day in [first, second] {
            try logbook.updateDay(day)
            try logbook.noteSetup(of: day)
        }
        let splits = SetupComparison.splits(in: logbook.entries())
        #expect(splits.contains(.setup))
        #expect(splits.contains(.item(.coldPressure(.frontLeft))))
        #expect(!splits.contains(.tyres))
    }

    @Test func aNameTyresOrOneValueIsASetupToNoteAndTheWeatherIsNot() {
        #expect(!SessionConditions().hasSetupToNote)
        #expect(!SessionConditions(weather: .sunny, ambientCelsius: 20, setup: "Softer rear bar").hasSetupToNote)
        #expect(SessionConditions(tyres: "RE-71RS").hasSetupToNote)
        var named = SessionConditions()
        named.sheet.name = "Base"
        #expect(named.hasSetupToNote)
        var oneValue = SessionConditions()
        SetupItem.camber(.frontLeft).set("-2", in: &oneValue.sheet, units: Self.psi)
        #expect(oneValue.hasSetupToNote)
    }

    @Test func theUndoNameSaysHowManySessions() {
        #expect(LogbookEditName.notingSetup(1) == "Note Setup on Session")
        #expect(LogbookEditName.notingSetup(3) == "Note Setup on 3 Sessions")
    }
}
