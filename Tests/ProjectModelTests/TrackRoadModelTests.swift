import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// A project's own copy of its circuit's edges and the map that draws them (#918).
@Suite("The road in a project (#918)")
struct TrackRoadModelTests {
    static let edges = TrackDefinitionEdgesTests.edges()

    static func definition(_ edges: TrackEdges?) -> TrackDefinition {
        TrackDefinitionEdgesTests.definition(edges: edges)
    }

    static func project(road: Bool = true, edges: TrackEdges? = TrackRoadModelTests.edges) -> Project {
        var settings = DataInputSettings(circuitID: "Q1")
        settings.trackEdges = edges
        var map = TrackMapParams()
        map.showRoad = road
        map.roadColor = RGBAColor(red: 0.5, green: 0.4, blue: 0.2)
        map.roadLeastWidth = 9
        return Project(
            inputs: [Input(label: "data", source: MediaReference(path: "session.csv"), kind: .data(settings))],
            displayObjects: [DisplayObject(label: "Map", inputID: nil, frame: .full, kind: .trackMap(map))])
    }

    static func map(_ kind: DisplayObjectKind?) -> TrackMapParams? {
        guard case .trackMap(let params) = kind else { return nil }
        return params
    }

    // MARK: - The file

    @Test func theRoadAndTheEdgesAreKept() throws {
        let opened = try Project.decode(try Self.project().encoded())
        #expect(opened.schemaVersion == 18 && Project.currentSchemaVersion == 18)
        let params = try #require(Self.map(opened.displayObjects.first?.kind))
        #expect(params == Self.map(Self.project().displayObjects.first?.kind))
        #expect(params.showRoad && params.roadLeastWidth == 9)
        #expect(opened.dataInputs.first?.dataSettings?.trackEdges == Self.edges.sanitised())
    }

    @Test func aNewMapDrawsNoRoad() throws {
        #expect(!TrackMapParams().showRoad)
        let text = String(data: try Self.project(road: false).encoded(), encoding: .utf8)
        #expect(text?.contains("\"showRoad\" : false") == true, "always written")
    }

    /// Whatever the file says: no build before could draw a road, so none that says 17 has one.
    @Test func aProjectSavedAtSchema17HasNoRoadAndNoEdges() throws {
        var root = try #require(
            try JSONSerialization.jsonObject(with: try Self.project().encoded()) as? [String: Any])
        root["schemaVersion"] = 17
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.schemaVersion == 18)
        #expect(Self.map(opened.displayObjects.first?.kind)?.showRoad == false)
        #expect(opened.dataInputs.first?.dataSettings?.trackEdges == nil)
        #expect(opened.dataInputs.first?.dataSettings?.circuitID == "Q1", "nothing else is changed")
    }

    @Test func anOldTemplateAndStyleHaveNoRoad() throws {
        func aged(_ data: Data) throws -> Data {
            var root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            root["formatVersion"] = 5
            return try JSONSerialization.data(withJSONObject: root)
        }
        let template = ProjectTemplate(name: "Mine", project: Self.project())
        let style = ObjectStyle(object: Self.project().displayObjects[0])
        #expect(ProjectTemplate.formatVersion == 6 && ObjectStyle.formatVersion == 6)
        #expect(Self.map(try ProjectTemplate(data: try template.data()).displayObjects.first?.kind)?.showRoad == true)
        #expect(Self.map(try ObjectStyle(data: try style.data()).kind)?.showRoad == true)
        let oldTemplate = try ProjectTemplate(data: try aged(try template.data()))
        #expect(Self.map(oldTemplate.displayObjects.first?.kind)?.showRoad == false)
        #expect(Self.map(try ObjectStyle(data: try aged(try style.data())).kind)?.showRoad == false)
    }

    @Test func damagedEdgesInAProjectAreNone() throws {
        var root = try #require(
            try JSONSerialization.jsonObject(with: try Self.project().encoded()) as? [String: Any])
        var inputs = try #require(root["inputs"] as? [[String: Any]])
        var kind = try #require(inputs[0]["kind"] as? [String: Any])
        var data = try #require(kind["data"] as? [String: Any])
        var settings = try #require(data["_0"] as? [String: Any])
        settings["trackEdges"] = ["left": [["latitude": 400, "longitude": 1]], "right": []]
        data["_0"] = settings
        kind["data"] = data
        inputs[0]["kind"] = kind
        root["inputs"] = inputs
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.dataInputs.first?.dataSettings?.circuitID == "Q1")
        #expect(opened.dataInputs.first?.dataSettings?.trackEdges == nil)
    }

    // MARK: - The project's copy and the circuit's

    @Test func theCopyIsTheCircuitsUntilTheCircuitsChange() throws {
        var settings = DataInputSettings(circuitID: "Q1")
        #expect(!settings.edgesDiffer(from: nil) && !settings.edgesDiffer(from: Self.definition(nil)))
        #expect(settings.edgesDiffer(from: Self.definition(Self.edges)), "measured since the file was added")
        settings.takeEdges(of: Self.definition(Self.edges))
        #expect(!settings.edgesDiffer(from: Self.definition(Self.edges)), "nothing more to offer")

        var moved = Self.edges
        moved.left[1].longitude += 1e-5
        #expect(settings.edgesDiffer(from: Self.definition(moved)), "put right by hand")
        var checked = Self.edges
        checked.uncertain = []
        #expect(settings.edgesDiffer(from: Self.definition(checked)), "looked at and found right")
        #expect(
            settings.edgesDiffer(from: Self.definition(TrackDefinitionEdgesTests.edges(points: 5))), "measured again")
        #expect(settings.edgesDiffer(from: Self.definition(nil)) && settings.edgesDiffer(from: nil), "taken away")
        settings.takeEdges(of: Self.definition(nil))
        #expect(settings.trackEdges == nil && !settings.edgesDiffer(from: nil))
    }

    /// The library's file keeps the time to a second and a project's does not, and either may have been
    /// measured again to the same places.
    @Test func onlyWhereTheyAreCounts() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "road-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = TrackLibrary(directory: folder)
        var edges = Self.edges
        edges.measured = Date(timeIntervalSince1970: 1_700_000_000.4)
        edges.left[0].latitude = 47.000_000_012_3
        try library.save(Self.definition(edges))
        let kept = try #require(library.definition(id: "Q1"))
        var project = Self.project(edges: nil)
        var settings = try #require(project.inputs[0].dataSettings)
        settings.takeEdges(of: Self.definition(edges))
        project.inputs[0].kind = .data(settings)
        let opened = try #require(try Project.decode(try project.encoded()).dataInputs.first?.dataSettings)
        #expect(!opened.edgesDiffer(from: kept))
        #expect(!settings.edgesDiffer(from: Self.definition(edges)), "and before either is read back")
        // Measured again on another photo, to the same places.
        var again = edges
        again.source.detail = "Another 2027"
        again.measured = Date()
        again.adjustedByHand = false
        #expect(!opened.edgesDiffer(from: Self.definition(again)))
    }
}

// MARK: - What the inspector says

extension TrackRoadModelTests {
    static let session: TelemetrySession = {
        let times = (0...40).map(Double.init)
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .distance, name: "d", unit: .meters, times: times, values: times.map { $0 * 30 })
            ],
            laps: [Lap(number: 1, start: 0, end: 40, isComplete: true)])
    }()

    static func settings(edges: TrackEdges? = TrackRoadModelTests.edges) -> DataInputSettings {
        var settings = DataInputSettings(circuitID: "Q1")
        settings.trackEdges = edges
        return settings
    }

    @Test func aSwitchThatCannotBeUsedSaysWhy() throws {
        let none = Self.settings(edges: nil)
        #expect(TrackRoadStanding(session: nil, settings: none, circuit: "Test") == .noData)
        #expect(TrackRoadStanding(session: Self.session, settings: none, circuit: nil) == .noCircuit)
        let unmeasured = try #require(TrackRoadStanding(session: Self.session, settings: none, circuit: "Test"))
        #expect(unmeasured == .noEdges(circuit: "Test") && !unmeasured.isRoad)
        #expect(unmeasured.text.contains("no track edges for Test") && unmeasured.text.contains("Track Edges…"))
        var lapless = Self.session
        lapless.laps = []
        #expect(TrackRoadStanding(session: lapless, settings: Self.settings(), circuit: "Test") == .noLap)
        var runs = Self.settings()
        runs.lapLine = LapLineSpec(latitude: 47, longitude: 11, headingDegrees: 0)
        runs.runFinishLine = LapLineSpec(latitude: 47.1, longitude: 11, headingDegrees: 0)
        #expect(TrackRoadStanding(session: Self.session, settings: runs, circuit: "Test") == .runs)
        #expect(TrackRoadStanding(session: Self.session, settings: Self.settings(), circuit: nil) == nil, "lay it")
        #expect(TrackRoadStanding(nil) == .elsewhere)
    }

    @Test func aRoadSaysHowMuchOfItThereIs() {
        let whole = TrackRoadStanding.road(share: 1, isPartUncertain: false)
        #expect(whole.isRoad && !whole.text.contains("%") && !whole.text.contains("Track Edges…"))
        let part = TrackRoadStanding.road(share: 0.998, isPartUncertain: true).text
        #expect(part.contains("99% of the lap") && part.contains("Track Edges…"), "never all of one with a gap")
    }

    @Test func theOfferIsWhatChanged() throws {
        func offer(_ mine: TrackEdges?, _ kept: TrackEdges?) -> CircuitEdgesOffer? {
            CircuitEdgesOffer(circuit: "Test", settings: Self.settings(edges: mine), definition: Self.definition(kept))
        }
        let other = TrackDefinitionEdgesTests.edges(points: 5)
        #expect(offer(nil, nil) == nil && offer(Self.edges, Self.edges) == nil)
        #expect(offer(nil, Self.edges)?.change == .new && offer(Self.edges, other)?.change == .changed)
        let gone = try #require(offer(Self.edges, nil))
        #expect(gone.change == .gone && gone.action == "Remove This Project's Edges")
        #expect(offer(nil, Self.edges)?.action == "Use the Circuit's Edges")
        // Only the circuit's, never a course laid out on it.
        var runs = Self.settings(edges: nil)
        runs.lapLine = LapLineSpec(latitude: 47, longitude: 11, headingDegrees: 0)
        runs.runFinishLine = LapLineSpec(latitude: 47.1, longitude: 11, headingDegrees: 0)
        #expect(CircuitEdgesOffer(circuit: "Test", settings: runs, definition: Self.definition(Self.edges)) == nil)
    }
}
