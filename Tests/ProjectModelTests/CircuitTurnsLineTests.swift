import CoreGraphics
import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #819: the circuit's card says how many turns it has, how many are named and whether they were
/// set by hand, so what Name Turns… kept shows on the card after Done.
@Suite("What the circuit's card says of its turns (#819)")
struct CircuitTurnsLineTests {
    @Test func countsTheTurnsAndTheNames() {
        #expect(
            CircuitTurnsLine.wording(turns: 12, named: 0, setByHand: false)
                == "12 turns found on the laps; none named yet.")
        #expect(
            CircuitTurnsLine.wording(turns: 12, named: 4, setByHand: false) == "12 turns found on the laps; 4 named.")
        #expect(
            CircuitTurnsLine.wording(turns: 12, named: 12, setByHand: false) == "12 turns found on the laps, all named."
        )
    }

    @Test func oneTurnIsSingular() {
        #expect(
            CircuitTurnsLine.wording(turns: 1, named: 0, setByHand: false)
                == "1 turn found on the laps; none named yet.")
        #expect(CircuitTurnsLine.wording(turns: 1, named: 1, setByHand: false) == "1 turn found on the laps, named.")
        #expect(CircuitTurnsLine.wording(turns: 3, named: 1, setByHand: false) == "3 turns found on the laps; 1 named.")
        #expect(CircuitTurnsLine.wording(turns: nil, named: 1, setByHand: false) == "1 turn named.")
        #expect(CircuitTurnsLine.wording(turns: nil, named: 1, setByHand: true) == "1 turn, set by hand and named.")
    }

    @Test func turnsSetByHandAreAllNamed() {
        #expect(
            CircuitTurnsLine.wording(turns: 9, named: 11, setByHand: true) == "11 turns, set by hand and all named.")
    }

    @Test func noTurnsFoundSaysWhereToAddThem() {
        #expect(
            CircuitTurnsLine.wording(turns: 0, named: 0, setByHand: false)
                == "The laps here find no turns; add them with Name Turns…")
    }

    @Test func aNameForATurnThisLapDoesNotFindIsNotCounted() {
        #expect(
            CircuitTurnsLine.wording(turns: 2, named: 5, setByHand: false) == "2 turns found on the laps, all named.")
    }

    @Test func nothingToSayWithNoLapAndNoName() {
        #expect(CircuitTurnsLine.wording(turns: nil, named: 0, setByHand: false) == nil)
        #expect(CircuitTurnsLine.wording(turns: nil, named: 3, setByHand: false) == "3 turns named.")
    }

    @Test func readsTheCircuitsDefinition() {
        #expect(CircuitTurnsLine.make(definition: nil, turns: 4) == "4 turns found on the laps; none named yet.")
        var definition = TrackDefinition(circuitID: "Q1", name: "Test", latitude: 47, longitude: 11)
        definition.turnNames = [
            TurnName(label: "1", latitude: 47.001, longitude: 11.001),
            TurnName(label: "3a", latitude: 47.002, longitude: 11.002),
        ]
        #expect(CircuitTurnsLine.make(definition: definition, turns: 4) == "4 turns found on the laps; 2 named.")
        definition.turnsSetByHand = true
        #expect(CircuitTurnsLine.make(definition: definition, turns: 4) == "2 turns, set by hand and all named.")
        // A definition from before names were pinned named its corners by a list, blanks unnamed.
        let legacy = TrackDefinition(
            circuitID: "Q1", name: "Test", latitude: 47, longitude: 11, cornerLabels: ["1", "", "Carousel"])
        #expect(CircuitTurnsLine.make(definition: legacy, turns: 4) == "4 turns found on the laps; 2 named.")
    }
}

/// #819: a click adds a turn where the drawn line passes within reach, not only near the lap's
/// points, which stand apart once the map is zoomed in.
@Suite("Where a click on the line adds a turn (#819)")
struct LineReachTests {
    // Points 40 pt apart along a line, as the lap's points stand on a map zoomed in far.
    let points = (0..<5).map { CGPoint(x: Double($0) * 40, y: 100) }

    @Test func aClickOnTheLineBetweenTwoPointsReachesIt() {
        // 20 pt from either point, but on the line.
        #expect(LineReach.index(near: CGPoint(x: 60, y: 100), on: points, within: 10) != nil)
        #expect(LineReach.index(near: CGPoint(x: 52, y: 106), on: points, within: 10) == 1)
        #expect(LineReach.index(near: CGPoint(x: 70, y: 94), on: points, within: 10) == 2)
    }

    @Test func aClickOutOfReachAddsNothing() {
        #expect(LineReach.index(near: CGPoint(x: 60, y: 111), on: points, within: 10) == nil)
        #expect(LineReach.index(near: CGPoint(x: 200, y: 100), on: points, within: 10) == nil)
    }

    @Test func theNearestStretchWinsWhereTwoPassClose() {
        let hairpin = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 12), CGPoint(x: 0, y: 12)]
        #expect(LineReach.index(near: CGPoint(x: 10, y: 4), on: hairpin, within: 10) == 0)
        #expect(LineReach.index(near: CGPoint(x: 10, y: 8), on: hairpin, within: 10) == 3)
    }

    @Test func oneOrNoPoints() {
        #expect(LineReach.index(near: .zero, on: [], within: 10) == nil)
        #expect(LineReach.index(near: CGPoint(x: 3, y: 4), on: [.zero], within: 10) == 0)
        #expect(LineReach.index(near: CGPoint(x: 30, y: 40), on: [.zero], within: 10) == nil)
    }
}
