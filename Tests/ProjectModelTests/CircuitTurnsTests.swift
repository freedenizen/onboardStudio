import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #794: a project keeps the turns it was given, and takes the circuit's, set in the Logbook, only
/// when told to (Use the Circuit's Turns).
@Suite("A project's turns and the circuit's (#794)")
struct CircuitTurnsTests {
    static let named = [
        TurnName(label: "1", latitude: 47.001, longitude: 11.001),
        TurnName(label: "2", latitude: 47.002, longitude: 11.002),
    ]
    static let set = named + [TurnName(label: "2a", latitude: 47.003, longitude: 11.003)]

    static var circuit: TrackDefinition {
        var definition = TrackDefinition(circuitID: "Q1", name: "Test", latitude: 47, longitude: 11, turnNames: set)
        definition.turnsSetByHand = true
        return definition
    }

    static var project: Project {
        var settings = DataInputSettings(circuitID: "Q1", turnNames: named)
        settings.configuration = nil
        return Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.csv"), kind: .data(settings))
        ])
    }

    @Test func aSavedProjectOpensWithTheTurnsItHad() throws {
        // Saved by the build before #794, at the schema it wrote: its corners are found on the laps
        // and named by its own list, whatever the circuit's definition says now.
        var root = try #require(try JSONSerialization.jsonObject(with: try Self.project.encoded()) as? [String: Any])
        var inputs = try #require(root["inputs"] as? [[String: Any]])
        var kind = try #require(inputs[0]["kind"] as? [String: Any])
        var data = try #require(kind["data"] as? [String: Any])
        data.removeValue(forKey: "turnsSetByHand")
        kind["data"] = data
        inputs[0]["kind"] = kind
        root["inputs"] = inputs
        root["schemaVersion"] = 10
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.turnNames == Self.named)
        #expect(!settings.turnsSetByHand)
        // And it is offered the circuit's.
        #expect(settings.turnsDiffer(from: Self.circuit))
    }

    @Test func takingTheCircuitsTurnsGivesTheListAndKeepsIt() throws {
        var settings = try #require(Self.project.dataInputs.first?.dataSettings)
        settings.cornerLabels = ["old"]
        settings.takeTurns(of: Self.circuit)
        #expect(settings.turnNames == Self.set && settings.turnsSetByHand && settings.cornerLabels.isEmpty)
        #expect(!settings.turnsDiffer(from: Self.circuit), "nothing more to offer")
        var project = Self.project
        project.inputs[0].kind = .data(settings)
        let again = try Project.decode(try project.encoded()).dataInputs.first?.dataSettings
        #expect(again?.turnsSetByHand == true && again?.turnNames == Self.set)
    }

    @Test func aCircuitWithNoTurnsOffersNothing() throws {
        let settings = try #require(Self.project.dataInputs.first?.dataSettings)
        let bare = TrackDefinition(circuitID: "Q1", name: "Test", latitude: 47, longitude: 11)
        #expect(!settings.turnsDiffer(from: bare), "a circuit that keeps only a line or a plan has no turns to give")
        var renamed = Self.circuit
        renamed.turnsSetByHand = false
        renamed.turnNames = [TurnName(label: "Carousel", latitude: 47.001, longitude: 11.001)]
        #expect(settings.turnsDiffer(from: renamed), "names changed in the Logbook are offered too")
    }
}
