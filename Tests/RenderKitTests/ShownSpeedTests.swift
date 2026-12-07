import ProjectModel
import TelemetryKit
import Testing

@testable import RenderKit

/// Synchronize reads speed as the speedometer on screen shows it (#792): it read mph beside a
/// dial just set to km/h.
@Suite("Speed as shown on screen")
struct ShownSpeedTests {
    static let inputID = InputID()

    /// A file that recorded mph; the builder stores it in m/s.
    func session() -> TelemetrySession {
        SessionBuilder.build(
            RawTable(
                info: SessionInfo(sourceFormat: "test"), times: [0, 1],
                columns: [RawColumn(name: "Speed", unit: .milesPerHour, suggestedRole: .speed, values: [60, 70])]))
    }

    func project(_ objects: [DisplayObject] = []) -> Project {
        Project(
            inputs: [
                Input(
                    id: Self.inputID, label: "data", source: MediaReference(path: "x.csv"),
                    kind: .data(DataInputSettings()))
            ],
            displayObjects: objects)
    }

    func shown(_ project: Project, app: SpeedUnitSetting = .automatic) -> DisplayUnits.Conversion? {
        RenderPlanner.shownSpeed(
            of: Self.inputID, in: project, sessions: [Self.inputID: session()], appSpeedUnit: app,
            regionalSpeedUnit: .kph)
    }

    func speedometer(_ unit: SpeedUnitSetting, visible: Bool = true) -> DisplayObject {
        var object = DisplayObject.makeDefault(
            kind: .speedometer(GaugeParams.speedometer(unit: unit)), inputID: Self.inputID, index: 0)
        object.isVisible = visible
        return object
    }

    @Test func theSpeedometersUnitWins() throws {
        let shown = try #require(shown(project([speedometer(.kph)]), app: .mph))
        #expect(shown.label == "km/h")
        let converted = try #require(shown.from.convert(10, to: shown.to))
        #expect(abs(converted - 36) < 1e-9)
    }

    @Test func aHiddenSpeedometerIsNotWhatIsOnScreen() throws {
        let shown = try #require(shown(project([speedometer(.kph, visible: false)]), app: .metersPerSecond))
        #expect(shown.label == "m/s")
    }

    @Test func withoutASpeedometerItIsWhatANewOneWouldShow() throws {
        #expect(try #require(shown(project())).label == "mph", "the file recorded mph")
        #expect(try #require(shown(project(), app: .kph)).label == "km/h")
        var pinned = project()
        pinned.settings.speedUnit = .metersPerSecond
        #expect(try #require(shown(pinned, app: .kph)).label == "m/s")
    }

    @Test func noDataNoReading() {
        let shown = RenderPlanner.shownSpeed(
            of: Self.inputID, in: project(), sessions: [:], appSpeedUnit: .automatic)
        #expect(shown == nil)
    }
}
