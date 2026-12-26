import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: a circuit's definition handed on, and what its card says before it changes anything.
@Suite("A circuit's definition from its card (#934)")
struct CircuitDefinitionFileTests {
    static let line = LapLineSpec(latitude: 50, longitude: 6)

    private func file(_ id: String?, _ configuration: String? = nil) -> TrackDefinition {
        TrackDefinition(
            circuitID: id, configuration: configuration, name: "As Named", latitude: 50, longitude: 6,
            startFinish: Self.line)
    }

    @Test func aFileForAnotherCircuitOrConfigurationIsToldFromOneForThis() {
        func place(_ file: TrackDefinition, at key: String) -> CircuitDefinitionFile {
            CircuitDefinitionFile(file, askedAt: key) { ["Q1": "Sonoma", "Q2": "Spa"][$0] }
        }
        let short = CircuitKey.make("Q1", configuration: "Short")
        #expect(place(file("Q1"), at: "Q1") == .here && place(file("Q1", "Short"), at: short) == .here)
        #expect(place(file("Q2"), at: "Q1") == .elsewhere(title: "Spa"))
        #expect(
            place(file("Q1", "Short"), at: "Q1")
                == .elsewhere(title: CircuitKey.title("Sonoma", configuration: "Short")))
        #expect(place(file("Q1"), at: short) == .elsewhere(title: "Sonoma"))
        #expect(place(file("Q9"), at: "Q1") == .unknown(name: "As Named"))
        #expect(place(file(nil), at: "Q1") == .unknown(name: "As Named"))
    }

    @Test func theCardGoesBackToWhatCameWithTheAppElseToNothing() {
        #expect(CircuitDefinitionReset(shipped: file("Q1")) == .builtIn)
        #expect(CircuitDefinitionReset(shipped: nil) == .remove)
        #expect(CircuitDefinitionReset.builtIn.title == "Use the Built-In Line and Sectors")
        #expect(
            CircuitDefinitionReset.builtIn.words(sectors: SectorSpec())
                == "The line that came with the app takes the place of yours. "
                + "A lap will have 3 sectors of equal length.")
        #expect(
            CircuitDefinitionReset.remove.words(sectors: SectorSpec(mode: .equalDistance, count: 1))
                == "Sessions the line timed keep their laps, and new ones are not timed by it. "
                + "A lap will have no sectors.")
        #expect(
            CircuitDefinitionReset.remove.words(sectors: SectorSpec(), goesByUsualLayout: true)
                .hasPrefix("This configuration goes by the usual layout's line then."))
    }

    @Test func theQuestionSaysInASentenceHowALapWillBeSplit() {
        func gates(_ count: Int) -> SectorSpec {
            SectorSpec(mode: .manual, lines: Array(repeating: Self.line, count: count))
        }
        let sentences: [(SectorSpec, String)] = [
            (SectorSpec(count: 2), "A lap will have 2 sectors of equal length."),
            (SectorSpec(mode: .cornerAware, count: 4), "A lap will have 4 sectors, divided on the straights."),
            (gates(1), "A lap will be divided by a gate."), (gates(2), "A lap will be divided by 2 gates."),
            (SectorSpec(count: 1), "A lap will have no sectors."),
            (SectorSpec(mode: .cornerAware, count: 1), "A lap will have no sectors."),
            (gates(0), "A lap will have no sectors."),
        ]
        for (sectors, sentence) in sentences {
            for reset in [CircuitDefinitionReset.builtIn, .remove] {
                #expect(reset.words(sectors: sectors).hasSuffix(". \(sentence)"))
            }
            #expect(
                CircuitDefinitionReset.remove.words(sectors: sectors, goesByUsualLayout: true)
                    == "This configuration goes by the usual layout's line then. \(sentence)")
        }
    }

    /// What is said with no session in hand, as from the card, and what a line taken away reaches.
    @Test func fromTheCardNoSessionIsTheOther() {
        let own = LapLineSpec(latitude: 51, longitude: 6)
        func entry(_ configuration: String?, _ timing: SessionTiming) -> LogbookEntry {
            CircuitRetimingTests.entry(timing, configuration: configuration)
        }
        let key = CircuitKey.make("Q1", configuration: "Short")
        let all = [
            entry(nil, .circuit(Self.line)), entry("Short", .circuit(own, configuration: "Short")),
            entry("Short", .file()),
        ]
        let kept: (String) -> LapLineSpec? = { ["Q1": Self.line, key: own][$0] }
        let ofShort = CircuitRetiming(of: all, moving: key, to: nil, removingLine: true, isFromCard: true, kept: kept)
        #expect(ofShort.toTime == [all[1].id])
        #expect(ofShort.words() == "Times 1 session here again; 1 keeps its file's laps.")
        let ofUsual = CircuitRetiming(of: all, moving: "Q1", to: nil, removingLine: true, isFromCard: true, kept: kept)
        #expect(ofUsual.due.isEmpty && ofUsual.words() == "No session here is timed again.")
        let split = CircuitRetiming(
            of: all, moving: key, to: nil, isFromCard: true, sectors: SectorSpec(mode: .equalDistance, count: 4),
            kept: kept)
        #expect(split.words() == "Splits 2 sessions here into these sectors.")
    }

    // MARK: - What a file says, and does not

    private func received(_ json: String) throws -> ReceivedDefinition {
        try ReceivedDefinition(
            Data(#"{"circuitID": "Q1", "name": "Sonoma", "latitude": 50, "longitude": 6\#(json)}"#.utf8))
    }

    /// A file is for the circuit the library would file it as, and is taken under the name that is kept there.
    @Test(arguments: ["club course", "CLUB-COURSE", "Clúb  Course"])
    func aFileIsForTheConfigurationItWouldBeFiledAs(spelling: String) throws {
        let key = CircuitKey.make("Q1", configuration: "Club Course")
        let file = try received(#", "configuration": "\#(spelling)""#)
        try #require(file.definition.id != key)
        #expect(CircuitDefinitionFile(file.definition, askedAt: key) { _ in "Sonoma" } == .here)
        #expect(file.filed(as: ["Q1", key]).definition.id == key)
        #expect(file.filed(as: ["Q1", "Q2|Club Course"]) == file, "none of its own kept")
        #expect(try received("").filed(as: [key, "Q1"]).definition.configuration == nil)
    }

    @Test func sectorsAreSaidOnlyWhereTheFileHasThem() throws {
        #expect(try !received("").saysSectors && !received(#", "sectors": null"#).saysSectors)
        #expect(try received(#", "sectors": {"count": 3}"#).saysSectors)
    }

    @Test func noMoreSectorsAreTakenThanTheSheetHas() throws {
        func gates(_ count: Int) throws -> String {
            let spec = SectorSpec(mode: .manual, lines: Array(repeating: Self.line, count: count))
            return #", "sectors": \#(try #require(String(data: JSONEncoder().encode(spec), encoding: .utf8)))"#
        }
        #expect(try received("").asksTooMuch == nil && received(gates(11)).asksTooMuch == nil)
        #expect(try received(#", "sectors": {"count": 12}"#).asksTooMuch == nil)
        #expect(
            try received(#", "sectors": {"count": 40}"#).asksTooMuch
                == "asks for 40 sectors, and a lap can have 12 at most")
        #expect(try received(gates(12)).asksTooMuch == "asks for 13 sectors, and a lap can have 12 at most")
    }

    @Test func edgesThatAreNoCircuitsAreSaidToBeLeftOut() throws {
        #expect(try received("").leftOut == nil && received(#", "edges": null"#).leftOut == nil)
        let unsound = try received(#", "edges": {"left": [{"latitude": 50, "longitude": 6}], "right": []}"#)
        #expect(unsound.leftOut == "The edges in the file cannot be a circuit's, and are left out.")
        var sound = unsound.definition
        sound.edges = TrackDefinitionEdgesTests.edges()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).onboardtrack")
        defer { try? FileManager.default.removeItem(at: url) }
        try TrackLibrary.write(sound, to: url)
        let read = try ReceivedDefinition(from: url)
        #expect(read.leftOut == nil && read.definition.edges != nil && read.saysSectors)
    }

    // MARK: - How it is asked, and what it is called

    /// What takes something away is not done by Return, nor is what another circuit is given.
    @Test func returnTakesNothingAway() {
        #expect(CircuitDefinitionReset.remove.kind.isDestructive && CircuitDefinitionReset.remove.kind.returnCancels)
        let builtIn = CircuitDefinitionReset.builtIn.kind
        #expect(builtIn == .change && !builtIn.isDestructive && !builtIn.returnCancels)
        #expect(CircuitQuestionKind.removal.isAlwaysAsked && CircuitQuestionKind.elsewhere.isAlwaysAsked)
        #expect(!CircuitQuestionKind.change.isAlwaysAsked)
        #expect(CircuitQuestionKind.elsewhere.returnCancels && !CircuitQuestionKind.elsewhere.isDestructive)
    }

    @Test func whatIsPutBackIsNamedByWhatItIs() {
        typealias Name = LogbookEditName
        #expect(Name.puttingBack(line: false, sectors: false, turns: true) == "Put Back Turns")
        #expect(Name.puttingBack(line: false, sectors: false, edges: true) == "Put Back Track Edges")
        #expect(
            Name.puttingBack(line: false, sectors: false, turns: true, edges: true) == "Put Back Turns and Track Edges")
        #expect(Name.puttingBack(line: true, sectors: false, turns: true) == "Put Back Track Definition")
        #expect(Name.puttingBack(line: false, sectors: true, edges: true) == "Put Back Track Definition")
        #expect(Name.puttingBack(line: false, sectors: true) == "Put Back Sectors")
    }

    // MARK: - Set Start/Finish… in an import's report

    /// Ready to place a line, whose the first one is: the circuit's where the app knows it, else the session's own.
    @Test func aLineIsPlacedForASessionWithADriveAndNoLaps() {
        var entry = CircuitRetimingTests.entry(nil, laps: 0)
        entry.gpsMeasurement = LogbookEntry.gpsMeasurement
        #expect(entry.isUntimed && !entry.needsLine, "no position, so no map to place one on")
        entry.gps = GPSQuality(rateHertz: 10, precisionMeters: 1)
        #expect(entry.needsLine)
        func placing(knows: Bool = true, at keys: Set<String> = []) -> SessionTiming.Source? {
            entry.placing(knowsCircuit: knows) { keys.contains($0) ? Self.line : nil }
        }
        #expect(placing() == .circuit && placing(knows: false) == .own && placing(at: ["Q2"]) == .circuit)
        // The circuit's line gave it no laps, and moving that would move it for every session there.
        #expect(placing(at: ["Q1"]) == .own)
        entry.configuration = "Short"
        #expect(placing(at: ["Q1"]) == .own, "it goes by the usual layout's")
        #expect(placing(at: ["Q1|Short"]) == .own && placing(at: ["Q1|Long"]) == .circuit)
        entry.configuration = nil
        #expect(CircuitTimingSession(in: [entry], at: "Q1")?.choosing == .circuit, "the card is the circuit's")
        entry.lapTiming = .file()
        #expect(!entry.needsLine && placing() == nil)
    }
}
