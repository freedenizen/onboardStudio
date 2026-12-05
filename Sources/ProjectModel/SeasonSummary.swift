import Foundation
import TelemetryKit

/// A year of track days on one page (#355): how much was driven, where the bests fell, which
/// corner moved most, and what is still planned — everything the logbook already holds, composed.
public struct SeasonSummary: Sendable, Equatable {
    public struct CircuitBest: Sendable, Equatable, Identifiable {
        public var id: String { circuitKey }
        public var circuitKey: String
        public var title: String
        public var best: Double
        public var date: Date?
        public var car: String
        /// Track days at the circuit that year, not sessions (#426).
        public var visits: Int
        /// Whether that best was a new personal best when it was set.
        public var isNewPersonalBest: Bool
    }

    public struct CornerMovement: Sendable, Equatable {
        public var circuitTitle: String
        public var label: String
        /// Seconds, negative = quicker through the corner than the visit before.
        public var change: Double
    }

    public struct OpenPlan: Sendable, Equatable, Identifiable {
        public var id: String { circuitTitle }
        public var circuitTitle: String
        public var experiments: [String]
    }

    /// The circuit a season is limited to (#758): the one chosen in the Logbook's sidebar, or the
    /// circuit of the track day chosen there.
    public struct Circuit: Sendable, Equatable, Hashable {
        /// What the sessions are matched by: their circuit key (a configuration or course of its
        /// own, as the sidebar's circuits are), or for a track day's circuit, where they were driven
        /// whatever the layout. Empty for the sessions that name no circuit.
        public var key: String
        public var title: String
        public var byVenue: Bool

        public init(key: String, title: String, byVenue: Bool = false) {
            self.key = key
            self.title = title
            self.byVenue = byVenue
        }

        public func contains(_ entry: LogbookEntry) -> Bool {
            (byVenue ? LogbookFilter.venueKey(of: entry) : LogbookFilter.circuitKey(of: entry)) == key
        }

        /// Whether a goal or a plan kept under `circuitKey` is one of this circuit's.
        public func contains(circuitKey: String) -> Bool {
            (byVenue ? CircuitKey.base(of: circuitKey) : circuitKey) == key
        }
    }

    public var year: Int
    public var car: String?
    /// The circuit the season is limited to; `nil` for every circuit.
    public var circuit: Circuit?
    public var trackDays: Int
    public var sessions: Int
    public var laps: Int
    /// Metres, over the sessions whose file recorded a distance; `nil` when none did.
    public var distanceMeters: Double?
    public var personalBestsSet: Int
    public var circuitBests: [CircuitBest]
    public var mostImproved: CornerMovement?
    public var mostCostly: CornerMovement?
    public var openPlans: [OpenPlan]

    /// The years the logbook has sessions in — by the day driven, or entered — newest first.
    public static func years(in entries: [LogbookEntry]) -> [Int] {
        Array(Set(entries.map { Self.year(of: $0) })).sorted(by: >)
    }

    public static func year(of entry: LogbookEntry) -> Int {
        Calendar(identifier: .gregorian).component(.year, from: entry.when)
    }

    /// The season `year` (in `car`, and at `circuit`, when given), with the circuits' open plans
    /// from `plans`.
    public static func make(
        entries all: [LogbookEntry], year: Int, car: String? = nil, circuit: Circuit? = nil,
        plans: [TrackDefinition] = []
    ) -> SeasonSummary {
        let calendar = Calendar(identifier: .gregorian)
        let entries = all.filter { entry in
            Self.year(of: entry) == year
                && (car.map { $0.isEmpty || entry.car.caseInsensitiveCompare($0) == .orderedSame } ?? true)
                && (circuit?.contains(entry) ?? true)
        }
        let days = Set(entries.map { calendar.startOfDay(for: $0.when) })
        let distances = entries.compactMap(\.distanceMeters)
        let setters = PersonalBests.entriesSettingBests(in: all)
        var bests: [CircuitBest] = []
        for group in LogbookFilter.circuits(in: entries) {
            guard case .circuit(let key, let title) = group.scope,
                let best = PersonalBests.best(in: entries, circuitKey: key, car: car)
            else { continue }
            bests.append(
                CircuitBest(
                    circuitKey: key, title: title, best: best.seconds, date: best.date, car: best.car,
                    visits: PersonalBests.trackDays(in: entries, circuitKey: key, calendar: calendar),
                    isNewPersonalBest: setters.contains(best.entryID)))
        }
        var movements: [CornerMovement] = []
        for best in bests {
            for trend in LogbookTrends.cornerTrends(
                for: entries, circuitKey: best.circuitKey, car: car, calendar: calendar)
            {
                if let change = trend.timeChange {
                    movements.append(CornerMovement(circuitTitle: best.title, label: trend.label, change: change))
                }
            }
        }
        let visited = Set(bests.map(\.circuitKey))
        let open = plans.compactMap { definition -> OpenPlan? in
            guard visited.contains(definition.id), let plan = definition.plan, !plan.experiments.isEmpty else {
                return nil
            }
            let experiments = plan.experiments.map { "\($0.title): \($0.text)" }
            return OpenPlan(circuitTitle: definition.name, experiments: experiments)
        }
        return SeasonSummary(
            year: year, car: car, circuit: circuit, trackDays: days.count, sessions: entries.count,
            laps: entries.reduce(0) { $0 + $1.completeLapCount },
            distanceMeters: distances.isEmpty ? nil : distances.reduce(0, +),
            personalBestsSet: entries.filter { setters.contains($0.id) }.count, circuitBests: bests,
            mostImproved: movements.filter { $0.change < -0.005 }.min { $0.change < $1.change },
            mostCostly: movements.filter { $0.change > 0.005 }.max { $0.change < $1.change }, openPlans: open)
    }

    /// The headline numbers as words, for the card and for VoiceOver.
    public var lines: [String] { lines(distance: .kilometres) }

    /// The same with what was driven in `distance` (#651).
    public func lines(distance: DistanceDisplayUnit) -> [String] {
        var lines = [
            "\(trackDays) track day\(trackDays == 1 ? "" : "s"), \(sessions) session\(sessions == 1 ? "" : "s"), "
                + "\(laps) lap\(laps == 1 ? "" : "s")"
        ]
        if let distanceMeters { lines.append("\(distance.text(meters: distanceMeters)) driven") }
        lines.append("\(personalBestsSet) personal best\(personalBestsSet == 1 ? "" : "s") set")
        for best in circuitBests {
            lines.append(
                "\(best.title): \(TimeParsing.lapTimeString(best.best))\(best.car.isEmpty ? "" : " in the \(best.car)")"
                    + (best.isNewPersonalBest ? " ★" : ""))
        }
        if let mostImproved {
            lines.append(
                "Most improved: \(mostImproved.circuitTitle) turn \(mostImproved.label), "
                    + String(format: "%.2f s quicker", -mostImproved.change))
        }
        if let mostCostly {
            lines.append(
                "Most costly: \(mostCostly.circuitTitle) turn \(mostCostly.label), "
                    + String(format: "%.2f s slower", mostCostly.change))
        }
        return lines
    }

    /// "Season 2026", "2026 in the Miata", "Season 2026 at Sonoma Raceway" (#758).
    public var title: String {
        let base = car.flatMap { $0.isEmpty ? nil : "\(year) in the \($0)" } ?? "Season \(year)"
        return base + place
    }

    /// What the page says when the season has no session: "No sessions in this year in the Miata
    /// at Sonoma Raceway."
    public var emptyMessage: String {
        "No sessions in this year\(car.map { $0.isEmpty ? "" : " in the \($0)" } ?? "")\(place)."
    }

    /// " at Sonoma Raceway", " with no circuit named", or nothing for every circuit.
    private var place: String {
        guard let circuit else { return "" }
        return circuit.key.isEmpty ? " with no circuit named" : " at \(circuit.title)"
    }
}

extension SeasonSummary {
    /// A circuit's best lap on one visit, for the *Best lap by visit* chart.
    public struct VisitBest: Sendable, Equatable, Identifiable {
        public var id: String { "\(circuit)-\(date.timeIntervalSinceReferenceDate)" }
        public var circuit: String
        /// When the visit's best session was driven.
        public var date: Date
        public var best: Double
        public var entryID: UUID
        /// Where the visit stands on the chart's x axis: its place among the season's visits.
        public var position: Double
    }

    /// One point per visit — a track day's best session (#426) — so a day of several sessions is
    /// not a vertical zigzag. The visits stand in the order they were made, one slot each, on an
    /// axis that `layout` labels with the visits' own dates (#790): on a time axis the ticks fell
    /// on round dates between them, and a month without a track day took as much room as one with.
    /// Every circuit's visits share the axis, so two circuits driven a day apart read in that order.
    public func bestByVisit(in entries: [LogbookEntry], calendar: Calendar = Calendar(identifier: .gregorian))
        -> (visits: [VisitBest], layout: TrendsChartLayout)
    {
        let byCircuit = circuitBests.map { best in
            let sessions = LogbookTrends.points(for: entries, circuitKey: best.circuitKey, car: car)
                .compactMap { point -> VisitBest? in
                    guard let entry = entries.first(where: { $0.id == point.entryID }),
                        Self.year(of: entry) == year, let seconds = point.best
                    else { return nil }
                    return VisitBest(
                        circuit: best.title, date: point.date, best: seconds, entryID: point.entryID, position: 0)
                }
            return Dictionary(grouping: sessions) { calendar.startOfDay(for: $0.date) }.values
                .compactMap { day in day.min { $0.best < $1.best } }
                .sorted { $0.date < $1.date }
        }
        let days = Set(byCircuit.joined().map { calendar.startOfDay(for: $0.date) }).sorted()
        let layout = TrendsChartLayout(dates: days, calendar: calendar, dayGap: 0)
        let slots = Dictionary(uniqueKeysWithValues: zip(days, layout.positions))
        let visits = byCircuit.flatMap { visits in
            visits.map { visit in
                var placed = visit
                placed.position = slots[calendar.startOfDay(for: visit.date)] ?? 0
                return placed
            }
        }
        return (visits, layout)
    }
}

/// What a choice in the Logbook's sidebar makes of the Season (#758): every choice there has an
/// effect to be seen on the page. A year sets the page's year; a car its car; a circuit limits it
/// to that circuit, and a track day to its circuit in its year; All Sessions is the whole year.
/// What the choice does not name goes back to every car and every circuit; the year stays the
/// page's unless the choice names one.
public struct SeasonFocus: Sendable, Equatable {
    /// The page's year, or `nil` to keep the one it shows.
    public var year: Int?
    /// The page's car; empty for every car.
    public var car: String
    public var circuit: SeasonSummary.Circuit?

    public init(year: Int? = nil, car: String = "", circuit: SeasonSummary.Circuit? = nil) {
        self.year = year
        self.car = car
        self.circuit = circuit
    }

    public static func of(_ scope: LogbookScope, days: [TrackDay]) -> SeasonFocus {
        switch scope {
        case .all: return SeasonFocus()
        case .year(let year): return SeasonFocus(year: year)
        case .car(let car): return SeasonFocus(car: car)
        case .circuit(let id, let title):
            return SeasonFocus(circuit: .init(key: id, title: id.isEmpty ? LogbookScope.noCircuit : title))
        case .day(let id, _):
            guard let day = days.first(where: { $0.id == id }) else { return SeasonFocus() }
            // Where the day was driven, whichever layout each session took.
            let venue = day.circuitKey.trimmingCharacters(in: .whitespaces)
            return SeasonFocus(
                year: day.year, circuit: .init(key: venue, title: venue.isEmpty ? "" : day.title, byVenue: true))
        }
    }
}
