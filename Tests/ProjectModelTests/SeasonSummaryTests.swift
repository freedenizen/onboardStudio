import Foundation
import Testing

@testable import ProjectModel

@Suite("Season summary (#355)")
struct SeasonSummaryTests {
    struct Spec {
        var hash: String
        var circuit: String
        var day: String
        var car: String
        var best: Double
        var laps: Int
        var distance: Double?
        var corners: [CornerRecord] = []
    }

    /// A catalogue id for Sonoma; anything else is a club circuit known by its track name.
    func session(_ spec: Spec) -> LogbookEntry {
        let known = spec.circuit.hasPrefix("Q")
        return LogbookEntry(
            file: .init(path: "/d/\(spec.hash).csv", contentHash: spec.hash, byteCount: 1, importerID: "x"),
            circuitID: known ? spec.circuit : nil, trackName: known ? nil : spec.circuit,
            date: ProjectDetails.day(spec.day),
            car: spec.car,
            laps: (1...spec.laps).map { .init(number: $0, seconds: spec.best + Double($0), isComplete: true) },
            bestLap: spec.best, bestLapNumber: 1, distanceMeters: spec.distance, corners: spec.corners)
    }

    func corner(_ label: String, time: Double) -> CornerRecord {
        CornerRecord(index: 0, label: label, brakePointMeters: 100, minimumSpeed: 20, exitSpeed: 30, timeInCorner: time)
    }

    @Test func aYearIsCountedAndItsBestsAndCornersFound() {
        let sonoma = "Q112563"
        let entries = [
            session(
                Spec(
                    hash: "a", circuit: sonoma, day: "2026-04-12", car: "Miata", best: 118.0, laps: 10,
                    distance: 25_000,
                    corners: [corner("4", time: 9.0), corner("7", time: 7.0)])),
            session(
                Spec(
                    hash: "b", circuit: sonoma, day: "2026-04-12", car: "Miata", best: 117.2, laps: 8, distance: 20_000)
            ),
            session(
                Spec(
                    hash: "c", circuit: sonoma, day: "2026-08-23", car: "Miata", best: 116.9, laps: 12,
                    distance: 30_000,
                    corners: [corner("4", time: 8.6), corner("7", time: 7.3)])),
            session(Spec(hash: "d", circuit: "Thunderhill", day: "2026-06-01", car: "GR86", best: 125.0, laps: 9)),
            session(Spec(hash: "e", circuit: sonoma, day: "2025-10-01", car: "Miata", best: 119.0, laps: 6)),
        ]
        #expect(SeasonSummary.years(in: entries) == [2026, 2025])
        var plan = TrackDefinition(circuitID: "Q112563", name: "Sonoma Raceway", latitude: 38, longitude: -122)
        plan.plan = NextSessionPlan(experiments: [PlannedExperiment(cornerLabel: "4", text: "Brake later.")])
        let elsewhere = TrackDefinition(
            circuitID: "Q999", name: "Elsewhere", latitude: 0, longitude: 0, plan: plan.plan)
        let season = SeasonSummary.make(entries: entries, year: 2026, plans: [plan, elsewhere])
        #expect(season.trackDays == 3 && season.sessions == 4 && season.laps == 39)
        #expect(season.distanceMeters == 75_000)
        #expect(season.personalBestsSet == 4, "every 2026 session bettered what came before it or was a first")
        #expect(season.circuitBests.map(\.title) == ["Sonoma Raceway", "Thunderhill"])
        // Three Sonoma sessions on two track days: two visits (#426).
        #expect(season.circuitBests[0].best == 116.9 && season.circuitBests[0].visits == 2)
        #expect(season.circuitBests[0].isNewPersonalBest)
        #expect(season.mostImproved?.label == "4" && abs((season.mostImproved?.change ?? 0) + 0.4) < 0.001)
        #expect(season.mostCostly?.label == "7")
        #expect(season.openPlans.map(\.circuitTitle) == ["Sonoma Raceway"], "an unvisited circuit's plan stays out")
        #expect(season.openPlans[0].experiments == ["Turn 4: Brake later."])
        #expect(season.lines[0] == "3 track days, 4 sessions, 39 laps")
        #expect(season.lines[1] == "75 km driven")
        #expect(season.title == "Season 2026")
        // Narrowed to a car, and a year with nothing.
        let gr86 = SeasonSummary.make(entries: entries, year: 2026, car: "GR86")
        #expect(gr86.sessions == 1 && gr86.circuitBests.first?.title == "Thunderhill")
        #expect(gr86.title == "2026 in the GR86")
        let empty = SeasonSummary.make(entries: entries, year: 2024)
        #expect(empty.sessions == 0 && empty.circuitBests.isEmpty && empty.distanceMeters == nil)
    }

    /// The Season limited to the circuit chosen in the Logbook's sidebar (#758): its totals, its
    /// best, its visits, and a heading that says so; nothing for a circuit not driven that year.
    @Test func aSeasonIsLimitedToACircuit() {
        let sonoma = "Q112563"
        let entries = [
            session(Spec(hash: "a", circuit: sonoma, day: "2026-04-12", car: "Miata", best: 118.0, laps: 10)),
            session(Spec(hash: "b", circuit: sonoma, day: "2026-08-23", car: "Miata", best: 116.9, laps: 12)),
            session(
                Spec(
                    hash: "c", circuit: "Thunderhill", day: "2026-06-01", car: "GR86", best: 125.0, laps: 9,
                    distance: 4_000)),
            session(Spec(hash: "d", circuit: "Thunderhill", day: "2025-06-01", car: "GR86", best: 126.0, laps: 5)),
        ]
        let thunderhill = SeasonSummary.Circuit(key: "Thunderhill", title: "Thunderhill")
        let season = SeasonSummary.make(entries: entries, year: 2026, circuit: thunderhill)
        #expect(season.trackDays == 1 && season.sessions == 1 && season.laps == 9)
        #expect(season.distanceMeters == 4_000)
        #expect(season.circuitBests.map(\.title) == ["Thunderhill"])
        #expect(season.circuitBests.first?.best == 125.0 && season.circuitBests.first?.visits == 1)
        #expect(season.title == "Season 2026 at Thunderhill")
        #expect(season.lines[0] == "1 track day, 1 session, 9 laps")
        // With a car as well, the heading names both.
        let inTheCar = SeasonSummary.make(entries: entries, year: 2026, car: "GR86", circuit: thunderhill)
        #expect(inTheCar.title == "2026 in the GR86 at Thunderhill")
        // A circuit with no session that year: nothing, said in words.
        let none = SeasonSummary.make(
            entries: entries, year: 2026, circuit: .init(key: "Laguna Seca", title: "Laguna Seca"))
        #expect(none.sessions == 0 && none.circuitBests.isEmpty && none.distanceMeters == nil)
        #expect(none.emptyMessage == "No sessions in this year at Laguna Seca.")
        #expect(SeasonSummary.make(entries: entries, year: 2026).emptyMessage == "No sessions in this year.")
        let wrongCar = SeasonSummary.make(entries: entries, year: 2026, car: "Miata", circuit: thunderhill)
        #expect(wrongCar.emptyMessage == "No sessions in this year in the Miata at Thunderhill.")
        // The sessions that name no circuit.
        let nameless = SeasonSummary.make(entries: entries, year: 2026, circuit: .init(key: "", title: "No circuit"))
        #expect(nameless.title == "Season 2026 with no circuit named")
    }

    /// R39-15: *Best lap by visit* puts each visit in a slot of its own, in the order the visits
    /// were made, on an axis labelled with the visits' own dates — not round dates between them.
    /// A day of two sessions is one point, its quicker session's; circuits share the axis.
    @Test func theBestLapByVisitStandsOnTheVisitsOwnDates() throws {
        let sonoma = "Q112563"
        let entries = [
            session(Spec(hash: "a", circuit: sonoma, day: "2026-04-12", car: "Miata", best: 118.0, laps: 10)),
            session(Spec(hash: "b", circuit: sonoma, day: "2026-04-12", car: "Miata", best: 117.2, laps: 8)),
            session(Spec(hash: "c", circuit: "Thunderhill", day: "2026-04-13", car: "Miata", best: 125.0, laps: 9)),
            session(Spec(hash: "d", circuit: sonoma, day: "2026-11-01", car: "Miata", best: 116.9, laps: 12)),
            session(Spec(hash: "e", circuit: sonoma, day: "2025-06-01", car: "Miata", best: 119.0, laps: 5)),
        ]
        let calendar = Calendar(identifier: .gregorian)
        let season = SeasonSummary.make(entries: entries, year: 2026)
        let (visits, layout) = season.bestByVisit(in: entries, calendar: calendar)
        let days = ["2026-04-12", "2026-04-13", "2026-11-01"].compactMap(ProjectDetails.day)
        #expect(layout.days.map(\.date) == days.map(calendar.startOfDay), "a label at each visit, and only there")
        #expect(layout.days.map(\.center) == [0, 1, 2], "one slot each: half a year between takes no more room")
        let sonomaVisits = visits.filter { $0.circuit == "Sonoma Raceway" }
        #expect(sonomaVisits.map(\.best) == [117.2, 116.9], "a day's quicker session; last year's is not this season")
        #expect(sonomaVisits.map(\.position) == [0, 2])
        #expect(visits.first { $0.circuit == "Thunderhill" }?.position == 1)
        #expect(layout.domain == -0.5...2.5)
    }

    /// What each choice in the sidebar makes of the Season (#758).
    @Test func theSidebarsChoiceFocusesTheSeason() {
        let day = TrackDay(date: ProjectDetails.day("2025-06-01") ?? Date(), trackName: "Thunderhill")
        let days = [day]
        #expect(SeasonFocus.of(.all, days: days) == SeasonFocus())
        #expect(SeasonFocus.of(.year(2025), days: days) == SeasonFocus(year: 2025))
        #expect(SeasonFocus.of(.car("GR86"), days: days) == SeasonFocus(car: "GR86"))
        #expect(
            SeasonFocus.of(.circuit(id: "Thunderhill", title: "Thunderhill"), days: days)
                == SeasonFocus(circuit: .init(key: "Thunderhill", title: "Thunderhill")))
        // A day: its circuit, whatever the layout, in its year.
        let focus = SeasonFocus.of(.day(id: day.id, title: day.label), days: days)
        #expect(focus.year == 2025 && focus.car.isEmpty)
        #expect(focus.circuit == .init(key: "Thunderhill", title: "Thunderhill", byVenue: true))
        var onTheLongCourse = session(
            Spec(hash: "e", circuit: "Thunderhill", day: "2025-06-01", car: "GR86", best: 126.0, laps: 5))
        onTheLongCourse.configuration = "Long Course"
        #expect(focus.circuit?.contains(onTheLongCourse) == true)
        #expect(SeasonSummary.Circuit(key: "Thunderhill", title: "Thunderhill").contains(onTheLongCourse) == false)
        // A day the logbook no longer has: the whole year.
        #expect(SeasonFocus.of(.day(id: UUID(), title: ""), days: days) == SeasonFocus())
    }
}
