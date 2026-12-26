import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: a goal is kept by what its turn is called. Turns nobody named are called by their place from the line, so
/// they are pinned to their bends before the line goes past one of them.
@Suite("Numbered turns stay on their bends when the line moves (#934)")
struct TurnPinsTests {
    /// Bends 500 metres or so apart, in the order driven.
    static let lap = (0..<5).map { index in
        Corner(
            startDistance: Double(index) * 500, endDistance: Double(index) * 500 + 100,
            apexDistance: Double(index) * 500 + 50, headingChangeDegrees: 90, lapLengthMeters: 2500,
            apexLatitude: 50 + Double(index) * 0.005, apexLongitude: 6)
    }
    /// The same bends from a line between the second and the third.
    static let moved = Array(lap[2...] + lap[..<2])

    static func goal(_ label: String, at key: String = "Q1") -> Goal {
        Goal(circuitKey: key, target: .cornerTime(label: label, seconds: 6))
    }

    static func definition(turns: [TurnName] = [], labels: [String] = []) -> TrackDefinition {
        TrackDefinition(
            circuitID: "Q1", name: "Test", latitude: 50, longitude: 6, cornerLabels: labels, turnNames: turns)
    }

    static func plan(_ labels: String...) -> NextSessionPlan {
        NextSessionPlan(experiments: labels.map { .init(cornerLabel: $0, text: "Brake later") })
    }

    static func pins(
        goals: [Goal] = [], plan: NextSessionPlan? = nil, definition: TrackDefinition? = nil, after: [Corner] = moved
    ) -> TurnPins? {
        TurnPins.Kept(definition: definition, key: "Q1", goals: goals, plan: plan)
            .flatMap { TurnPins($0, before: lap, after: after) }
    }

    @Test func aGoalsBendKeepsItsNumber() throws {
        let pins = try #require(Self.pins(goals: [Self.goal("5"), Self.goal("3"), Self.goal("9")]))
        #expect(pins.goalLabels == ["3", "5"] && pins.names.map(\.label) == ["1", "2", "3", "4", "5"])
        #expect(pins.words == "You have goals on turns 3 and 5 here. The turns keep their numbers.")
        let after = CornerNaming.names(for: Self.moved, pinned: pins.names)
        #expect(after.map(\.label) == ["3", "4", "5", "1", "2"])
    }

    /// Only when the circuit names none of its turns, something is kept on one of them, and it would be another.
    @Test func otherwiseNothingIsPinned() {
        let named = Self.definition(turns: [TurnName(label: "Hairpin", corner: Self.lap[0])].compactMap(\.self))
        #expect(Self.pins(goals: [Self.goal("3")], definition: named) == nil)
        #expect(Self.pins() == nil && Self.pins(goals: [Self.goal("3", at: "Q2")]) == nil)
        #expect(Self.pins(goals: [Goal(circuitKey: "Q1", target: .lapTime(seconds: 90))]) == nil)
        #expect(Self.pins(goals: [Self.goal("9")]) == nil, "a turn this lap does not have")
        #expect(Self.pins(goals: [Self.goal("3")], after: Self.lap) == nil)
        // A lap that finds one bend fewer at the end counts none of the others another way.
        #expect(Self.pins(goals: [Self.goal("3")], after: Array(Self.lap.dropLast())) == nil)
    }

    @Test func aPlanAndAnOldListOfNamesArePinnedToo() throws {
        let planned = try #require(Self.pins(plan: Self.plan("4", "")))
        #expect(planned.words == "Your plan here is for turn 4. The turns keep their numbers.")
        let both = try #require(Self.pins(goals: [Self.goal("4")], plan: Self.plan("4", "2")))
        #expect(both.words == "You have goals and a plan for turns 4 and 2 here. The turns keep their numbers.")
        // Those of a configuration that goes by the line too say whose they are.
        #expect(
            both.words(of: "Short")
                == "You have goals and a plan for turns 4 and 2 of Short. The turns keep their numbers.")
        #expect(planned.words(of: "Short") == "Your plan for Short is for turn 4. The turns keep their numbers.")
        #expect(Self.pins(goals: [Self.goal("1")])?.words.hasPrefix("You have a goal on turn 1 here.") == true)
        let old = Self.definition(labels: ["Hairpin", "", "Esses"])
        let pins = try #require(Self.pins(goals: [Self.goal("Esses")], definition: old))
        #expect(pins.names.map(\.label) == ["Hairpin", "2", "Esses", "4", "5"])
    }

    /// Pinning is naming: a file added later is matched to the usual layout by the numbers, and to another
    /// configuration by its own names, which it could be taken for before.
    @Test func laterFilesAreFiledByThePinnedTurnsAsByNamedOnes() throws {
        let pins = try #require(Self.pins(goals: [Self.goal("3")]))
        let club = Self.lap[..<4].compactMap { TurnName(label: "C\($0.apexDistance)", corner: $0) }
        #expect(ConfigurationMatch.agreement(of: Self.lap, with: club) >= ConfigurationMatch.minimumAgreement)
        #expect(ConfigurationMatch.agreement(of: Self.lap, with: pins.names) == 1)
        let short = Array(Self.lap[..<4])
        #expect(
            ConfigurationMatch.agreement(of: short, with: club)
                > ConfigurationMatch.agreement(of: short, with: pins.names))
    }
}
