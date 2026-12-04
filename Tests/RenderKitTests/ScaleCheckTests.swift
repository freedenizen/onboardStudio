import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import RenderKit

/// #789: a dial or a bar that reads past its own scale for much of the session is the sign of a
/// wrong channel, and is said, in the numbers the video draws.
@Suite("Scale check (#789)")
struct ScaleCheckTests {
    static let inputID = InputID()

    /// A tachometer's channel that is really a brake pressure: nought off the brake, past an
    /// 8,000 dial's top on it, for a third of the session.
    func session(rpm: [Double]) -> TelemetrySession {
        let times = rpm.indices.map { Double($0) / 10 }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(role: .rpm, name: "canbus_66569", unit: .none, times: times, values: rpm),
                Channel(
                    role: .speed, name: "speed", unit: .metersPerSecond, times: times,
                    values: times.map { 20 + $0 }),
            ])
    }

    static let brakePressure = (0..<300).map { $0 % 3 == 0 ? 11000.0 : 0 }
    static let engineSpeed = (0..<300).map { 2000 + Double($0 % 50) * 100 }

    func project(_ kind: DisplayObjectKind) -> (Project, DisplayObject) {
        var project = Project()
        project.inputs = [
            Input(
                id: Self.inputID, label: "data", source: MediaReference(path: "x.rcz"),
                kind: .data(DataInputSettings()))
        ]
        let object = DisplayObject(
            label: "Tachometer", inputID: Self.inputID, frame: UnitRect(x: 0, y: 0, width: 1, height: 1), kind: kind)
        project.displayObjects = [object]
        return (project, object)
    }

    func excursion(_ kind: DisplayObjectKind, rpm: [Double]) throws -> ScaleExcursion? {
        let (project, object) = project(kind)
        let sessions = [Self.inputID: session(rpm: rpm)]
        let binding = try #require(
            ScaleCheck.binding(
                for: object, in: project, sessions: sessions, appSpeedUnit: .automatic,
                globalAttributeMappings: AttributeMappingTable()))
        return ScaleCheck.excursion(of: binding, in: try #require(sessions[Self.inputID]))
    }

    @Test func aBrakePressureOnATachometerIsPastItsTop() throws {
        let reading = try #require(try excursion(.tachometer(.tachometer(max: 8000)), rpm: Self.brakePressure))
        #expect(reading.isOffScale())
        #expect(reading.isAbove() && !reading.isBelow())
        #expect(abs(reading.shareAbove - 1.0 / 3) < 0.01)
        #expect(reading.highest == 11000 && reading.lowest == 0)
    }

    @Test func theEngineSpeedStaysOnIt() throws {
        let reading = try #require(try excursion(.tachometer(.tachometer(max: 8000)), rpm: Self.engineSpeed))
        #expect(!reading.isOffScale())
    }

    /// The value as drawn: a dial in thousands divides by its divisor before it is compared.
    @Test func theDivisorIsApplied() throws {
        var dial = GaugeParams.tachometer(max: 8)
        dial.valueDivisor = 1000
        #expect(try #require(try excursion(.tachometer(dial), rpm: Self.engineSpeed)).isOffScale() == false)
        #expect(try #require(try excursion(.tachometer(dial), rpm: Self.brakePressure)).isOffScale())
    }

    @Test func aBarIsCheckedAsADialIs() throws {
        let bar = BarParams(channel: "rpm", label: "RPM", minValue: 0, maxValue: 8000)
        #expect(try #require(try excursion(.bar(bar), rpm: Self.brakePressure)).isOffScale())
        let below = BarParams(channel: "rpm", label: "RPM", minValue: 1000, maxValue: 20000)
        let reading = try #require(try excursion(.bar(below), rpm: Self.brakePressure))
        #expect(reading.isBelow() && !reading.isAbove(), "nought, under a scale that starts at 1,000")
    }

    /// A moment at the redline is not a wrong channel; the share is a parameter.
    @Test func theShareIsAParameter() {
        let values = (0..<100).map { $0 < 3 ? 8500.0 : 4000 }
        let reading = ScaleExcursion.measure(values, scale: 0...8000)
        #expect(reading?.isOffScale() == false)
        var strict = ScaleExcursion.Thresholds()
        strict.share = 0.01
        #expect(reading?.isOffScale(strict) == true)
        #expect(ScaleExcursion.measure([8100], scale: 0...8000)?.isOffScale() == false, "within the margin")
        #expect(ScaleExcursion.measure([], scale: 0...8000) == nil)
        #expect(ScaleExcursion.measure([1], scale: 5...5) == nil)
    }

    /// Objects with no scale, a speedometer still waiting to be fitted, and a channel the file
    /// does not have are not judged.
    @Test func onlyADialOrABarWithItsChannelIsJudged() throws {
        let (textProject, text) = project(.textData(TextDataParams(channel: "rpm", label: "RPM")))
        let sessions = [Self.inputID: session(rpm: Self.brakePressure)]
        #expect(
            ScaleCheck.binding(
                for: text, in: textProject, sessions: sessions, appSpeedUnit: .automatic,
                globalAttributeMappings: AttributeMappingTable()) == nil)
        let (speedProject, speedometer) = project(.speedometer(.speedometer()))
        #expect(
            ScaleCheck.binding(
                for: speedometer, in: speedProject, sessions: sessions, appSpeedUnit: .automatic,
                globalAttributeMappings: AttributeMappingTable()) == nil, "its scale waits for the data")
        var gauge = GaugeParams.tachometer()
        gauge.channel = "oilTemperature"
        #expect(try excursion(.gauge(gauge), rpm: Self.brakePressure) == nil)
        // A delta is worked out from the laps: past its scale says nothing about a column.
        let deltaBar = BarParams(channel: "lapDelta", label: "Delta", minValue: -2, maxValue: 2)
        let (deltaProject, delta) = project(.bar(deltaBar))
        #expect(
            ScaleCheck.binding(
                for: delta, in: deltaProject, sessions: sessions, appSpeedUnit: .automatic,
                globalAttributeMappings: AttributeMappingTable()) == nil)
        // A logger's own channel, bound directly, is read from a column and is judged.
        #expect(ScaleCheck.isReadFromAColumn(.canbus("66569")))
        #expect(!ScaleCheck.isReadFromAColumn(.lapDelta))
    }

    /// Only words come of it: the project and its objects are as they were.
    @Test func itChangesNothing() throws {
        let (project, object) = project(.tachometer(.tachometer(max: 8000)))
        let before = project
        _ = ScaleCheck.binding(
            for: object, in: project, sessions: [Self.inputID: session(rpm: Self.brakePressure)],
            appSpeedUnit: .automatic, globalAttributeMappings: AttributeMappingTable())
        #expect(project == before)
    }
}

@Suite("Off-scale wording (#789)")
struct OffScaleWordingTests {
    let english = Locale(identifier: "en_US")

    @Test func theInspectorNamesTheChannelItsRangeAndTheScale() {
        let reading = ScaleExcursion(lowest: 0, highest: 11200, shareBelow: 0, shareAbove: 0.25)
        let sentence = OffScaleWording.inspector(
            noun: "dial", attribute: "RPM", column: "canbus_66569", excursion: reading, scale: 0...8000,
            locale: english)
        #expect(
            sentence
                == "This dial reads RPM from canbus_66569, which runs from 0 to 11,200: above its scale of 0 to "
                + "8,000 for 25% of the session. If that column is not the RPM, choose another in Map Attributes, "
                + "or change the scale below.")
    }

    @Test func belowAndBothSayWhere() {
        let below = ScaleExcursion(lowest: -40, highest: 10, shareBelow: 0.5, shareAbove: 0)
        let low = OffScaleWording.inspector(
            noun: "bar", attribute: "Throttle", column: nil, excursion: below, scale: 0...100, locale: english)
        #expect(low.hasPrefix("This bar reads Throttle, which runs from -40 to 10: below its scale of 0 to 100"))
        #expect(low.contains("for 50% of the session"))
        #expect(low.contains("If that is not the Throttle"))
        let both = ScaleExcursion(lowest: -40, highest: 400, shareBelow: 0.2, shareAbove: 0.1)
        #expect(
            OffScaleWording.inspector(
                noun: "bar", attribute: "Throttle", column: nil, excursion: both, scale: 0...100, locale: english
            ).contains("outside its scale of 0 to 100 for 30%"))
    }

    @Test func theNextStepCountsTheGauges() {
        #expect(OffScaleWording.title(1) == "Check what 1 gauge reads")
        #expect(OffScaleWording.title(2) == "Check what 2 gauges read")
        #expect(OffScaleWording.detail(["Tachometer"]).hasPrefix("Tachometer reads past its scale"))
        #expect(OffScaleWording.detail(["Tachometer", "RPM Bar"]).hasPrefix("Tachometer and RPM Bar read past their"))
        #expect(OffScaleWording.detail(["A", "B", "C", "D"]).hasPrefix("A, B, C, and 1 more read"))
    }
}
