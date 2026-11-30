import Foundation
import Testing

@testable import ProjectModel

@Suite("Throttle and brake bars in Add Object (#706)")
struct BarTemplatesTests {
    func bar(_ name: String) throws -> BarParams {
        guard case .bar(let params) = try #require(DisplayObject.template(named: name)) else {
            throw CancellationError()
        }
        return params
    }

    func channel(_ identifier: String, unit: String = "", min: Double = 0, max: Double) -> ChannelSummary {
        ChannelSummary(identifier: identifier, name: identifier, unit: unit, minValue: min, maxValue: max)
    }

    @Test func theMenuNamesThrottleAndBrakeAndKeepsBar() throws {
        let names = DisplayObject.templates.map(\.name)
        #expect(names.contains("Throttle Bar") && names.contains("Brake Bar") && names.contains("Bar"))
        #expect(try bar("Throttle Bar").channel == "throttle")
        #expect(try bar("Brake Bar").channel == "brake")
        #expect(try bar("Brake Bar").label == "BRAKE")
    }

    @Test func aBrakeBarReadsThePressureWhenTheFileHasNoBrakeChannel() throws {
        let brake = try bar("Brake Bar")
        let pressures = [channel("speed", max: 50), channel("brakePressureFront", unit: "bar", max: 62)]
        #expect(brake.adapted(to: pressures).channel == "brakePressureFront")
        // The rear, when it is the only one.
        #expect(brake.adapted(to: [channel("brakePressureRear", max: 30)]).channel == "brakePressureRear")
    }

    @Test func aBrakeBarKeepsTheBrakeChannelWhenTheFileHasOne() throws {
        let brake = try bar("Brake Bar")
        let both = [channel("brake", unit: "%", max: 100), channel("brakePressureFront", unit: "bar", max: 62)]
        #expect(brake.adapted(to: both).channel == "brake")
    }

    @Test func aBrakeBarFindsAChannelTheLoggerNamedForTheBrake() throws {
        let brake = try bar("Brake Bar")
        let named = ChannelSummary(
            identifier: "aux:Brake_Pressure", name: "Brake_Pressure", unit: "bar", minValue: 0, maxValue: 20)
        #expect(brake.adapted(to: [channel("speed", max: 50), named]).channel == "aux:Brake_Pressure")
        // The attribute, when the file has that too.
        #expect(brake.adapted(to: [named, channel("brakePressureRear", max: 30)]).channel == "brakePressureRear")
    }

    @Test func aBrakeTemperatureOrBiasIsNotTheBrake() throws {
        let brake = try bar("Brake Bar")
        let others = ["Brake_Temp_FL", "brake bias", "Brake Disc Temperature", "BrakeLight"].map {
            ChannelSummary(identifier: "aux:" + $0, name: $0, minValue: 0, maxValue: 500)
        }
        #expect(brake.adapted(to: others) == brake)
    }

    @Test func aBrakeBarWithNothingToReadIsLeftAsItIs() throws {
        let brake = try bar("Brake Bar")
        #expect(brake.adapted(to: [channel("speed", max: 50)]) == brake)
        #expect(brake.adapted(to: []) == brake)
    }

    @Test func theScaleAndTheUnitAreTheFilesOwn() throws {
        let brake = try bar("Brake Bar")
        // A pressure: its own range and unit, not a percentage's.
        let pressure = [channel("brakePressureFront", unit: "bar", max: 62)]
        let onPressure = brake.adapted(to: pressure).fitted(to: pressure)
        #expect(onPressure.unitLabel == "bar")
        #expect(onPressure.minValue == 0 && onPressure.maxValue >= 62 && onPressure.maxValue < 100)
        // A switch: nought to one.
        let onSwitch = brake.fitted(to: [channel("brake", max: 1)])
        #expect(onSwitch.minValue == 0 && onSwitch.maxValue == 1)
        // A percentage keeps the hundred it reads to.
        let onPercent = brake.fitted(to: [channel("brake", unit: "%", max: 100)])
        #expect(onPercent.maxValue == 100 && onPercent.unitLabel == "%")
    }

    @Test func aBarOnAnotherChannelIsNotMoved() throws {
        let throttle = try bar("Throttle Bar")
        #expect(throttle.adapted(to: [channel("brakePressureFront", max: 62)]) == throttle)
    }

    @Test func theDeltaBarsAndTheLightsShareALineEach() throws {
        let menu = DisplayObject.templateMenu
        let delta = try #require(menu.first { $0.title == "Delta Bar" })
        #expect(delta.template == nil)
        #expect(delta.children.map(\.title) == ["Time", "Speed"])
        #expect(delta.children.map(\.template) == ["Delta Bar (time)", "Delta Bar (speed)"])
        let light = try #require(menu.first { $0.title == "Light" })
        #expect(light.children.map(\.title) == ["ABS", "Traction", "Brake"])
        #expect(light.children.map(\.template) == ["ABS Light", "Traction Light", "Brake Light"])
    }

    @Test func everyTemplateIsInTheMenuOnce() {
        let inMenu = DisplayObject.templateMenu.flatMap { $0.children.isEmpty ? [$0] : $0.children }.compactMap(
            \.template)
        #expect(inMenu.sorted() == DisplayObject.templates.map(\.name).sorted())
        #expect(Set(inMenu).count == inMenu.count)
    }

    /// The menu drops from the toolbar, and with a line for Image… under these it reaches the foot
    /// of a 768-point screen at twenty-five. One more and its last lines are below the screen,
    /// where a click does nothing: fold a variant into a line instead of adding one.
    @Test func theMenuIsNoLongerThanASmallScreenShows() {
        #expect(DisplayObject.templateMenu.count <= 24)
    }

    @Test func onlyTheNamedBarsNameTheirObject() {
        #expect(DisplayObject.templatesNamingTheirObject == ["Throttle Bar", "Brake Bar"])
        #expect(DisplayObject.templatesNamingTheirObject.isSubset(of: Set(DisplayObject.templates.map(\.name))))
    }
}
