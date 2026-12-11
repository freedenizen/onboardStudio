import Foundation
import Testing

@testable import ProjectModel

/// #817: a G plot with one axis mapped is not done. It still draws, so *Remove Them* leaves it
/// alone, but the attribute it lacks stays on the window's list and the next step says which.
@Suite("A G plot with one axis (#817)")
struct GPlotOneAxisTests {
    private func channels(_ names: [String]) -> [ChannelSummary] {
        names.map { ChannelSummary(identifier: $0, name: $0, unit: "") }
    }

    /// Classic Dash on one data input: speedometer, tachometer, map, G plot, two timers, gear.
    private func project(input: InputID) -> Project {
        var project = Project()
        project.displayObjects = ProjectTemplate.classicDash.displayObjects.map { object in
            var bound = object
            bound.inputID = input
            return bound
        }
        return project
    }

    @Test func oneAxisSetLeavesTheOtherWaiting() throws {
        let input = InputID()
        let project = project(input: input)
        let oneAxis = [input: channels(["speed", "rpm", "gear", "lateralG", "aux:y_acc"])]

        // Still drawing, so not among the objects Remove Them takes out.
        #expect(project.objectsWithoutData(oneAxis).isEmpty)
        let partial = project.objectsMissingPartOfTheirData(oneAxis)
        #expect(partial.map(\.object.label) == ["G"])
        #expect(partial.first?.missing == ["longitudinalG"])

        // The window keeps the row it lacks, and only that one.
        let waiting = project.channelsWaitingForData(oneAxis)
        #expect(waiting.map(\.identifier) == ["longitudinalG"])
        #expect(waiting.first?.reason == "G on the video has no data")
        #expect(project.channelsWaitingForData(oneAxis, input: input).count == 1)
        #expect(project.channelsWaitingForData(oneAxis, input: InputID()).isEmpty)
    }

    @Test func bothAxesSetIsDone() {
        let input = InputID()
        let both = [input: channels(["speed", "rpm", "gear", "lateralG", "longitudinalG"])]
        #expect(project(input: input).objectsMissingPartOfTheirData(both).isEmpty)
        #expect(project(input: input).channelsWaitingForData(both).isEmpty)
    }

    /// Neither axis is the old case: nothing to draw at all, for Remove Them, and not counted twice.
    @Test func neitherAxisIsNothingToDraw() {
        let input = InputID()
        let project = project(input: input)
        let none = [input: channels(["speed", "rpm", "gear"])]
        #expect(project.objectsWithoutData(none).map(\.label) == ["G"])
        #expect(project.objectsMissingPartOfTheirData(none).isEmpty)
        #expect(project.channelsWaitingForData(none).map(\.identifier) == ["lateralG", "longitudinalG"])
    }

    /// A graph's series are each the user's choice: one without data does not hold the step.
    @Test func aGraphWithAMissingSeriesIsNotHeldBack() {
        let input = InputID()
        var project = Project()
        project.displayObjects = [
            DisplayObject(
                label: "Trace", inputID: input, frame: UnitRect(x: 0, y: 0, width: 1, height: 1),
                kind: .graph(
                    GraphParams(series: [GraphSeries(channel: "speed"), GraphSeries(channel: "rpm")])))
        ]
        #expect(project.objectsMissingPartOfTheirData([input: channels(["speed"])]).isEmpty)
        #expect(project.channelsWaitingForData([input: channels(["speed"])]).isEmpty)
    }

    @Test func aHiddenGPlotIsNotCounted() {
        let input = InputID()
        var project = project(input: input)
        for index in project.displayObjects.indices where project.displayObjects[index].label == "G" {
            project.displayObjects[index].isVisible = false
        }
        #expect(project.objectsMissingPartOfTheirData([input: channels(["speed", "lateralG"])]).isEmpty)
    }

    @Test func theNextStepSaysWhichAxisIsMissing() {
        #expect(ObjectsWithoutDataWording.partTitle(1) == "Give 1 G plot its other axis")
        #expect(ObjectsWithoutDataWording.partTitle(2) == "Give 2 G plots their other axes")
        #expect(
            ObjectsWithoutDataWording.partDetail(["G"], missing: ["longitudinalG"])
                == "G draws one axis only. In Map Attributes, map the accelerometer axis along the car to "
                + "Longitudinal G.")
        #expect(
            ObjectsWithoutDataWording.partDetail(["G", "G 2"], missing: ["lateralG", "lateralG"])
                == "G and G 2 draw one axis only. In Map Attributes, map the accelerometer axis across the car "
                + "to Lateral G.")
        // Two plots each lacking a different axis: both named.
        let both = ObjectsWithoutDataWording.partDetail(["G", "G 2"], missing: ["lateralG", "longitudinalG"])
        #expect(both.hasSuffix("map a column to Lateral G and Longitudinal G."))
    }

    /// #817 (R40-08): a G plot waits for the accelerometer's axes, which have names; the sentence
    /// about numbered channels was the wrong reason.
    @Test func aGPlotWaitingOnRawAxesIsToldAboutTheAxes() {
        let alone = ObjectsWithoutDataWording.detail(["G"], unnamedChannels: 2, rawAxes: true, onlyGPlots: true)
        #expect(
            alone
                == "G draws nothing: the file's accelerometer is in the logger's own axes. In Map Attributes, map "
                + "the axis across the car to Lateral G and the one along it to Longitudinal G.")
        #expect(!alone.contains("RPM"))
        let mixed = ObjectsWithoutDataWording.detail(
            ["RPM", "Gear", "G"], unnamedChannels: 2, rawAxes: true, onlyGPlots: false)
        #expect(mixed.contains("2 channels named only by the logger's numbers, and its accelerometer in its own axes"))
        // Three lines beside the bar's buttons at the window's narrowest hold about 165 characters.
        #expect(alone.count <= 170 && mixed.count <= 170)
        // Without raw axes the sentences are what they were.
        #expect(
            ObjectsWithoutDataWording.detail(["G"], unnamedChannels: 2)
                == ObjectsWithoutDataWording.detail(["G"], unnamedChannels: 2, rawAxes: false, onlyGPlots: true))
    }
}

/// #817: a column read reversed is a field of the attribute mapping, which belongs to its column.
@Suite("Reading a column reversed (#817)")
struct ReversedMappingTests {
    @Test func anAbsentFieldIsReadAsItIsAndSavedAsBefore() throws {
        let old = Data(#"{"lateralG":{"source":"y_acc"}}"#.utf8)
        let table = try JSONDecoder().decode(AttributeMappingTable.self, from: old)
        #expect(table["lateralG"].reversed == nil)
        let encoded = try #require(String(bytes: try JSONEncoder().encode(table), encoding: .utf8))
        #expect(!encoded.contains("reversed"), "a mapping nobody reversed writes no new key")
    }

    @Test func itRoundTrips() throws {
        var table = AttributeMappingTable()
        table["lateralG"] = AttributeMapping(source: "y_acc", reversed: true)
        let decoded = try JSONDecoder().decode(AttributeMappingTable.self, from: try JSONEncoder().encode(table))
        #expect(decoded["lateralG"] == AttributeMapping(source: "y_acc", reversed: true))
        #expect(!AttributeMapping(reversed: true).isAutomatic)
    }

    /// A reversal goes with its column: an input that names another column does not inherit the
    /// project's reversal of the first.
    @Test func aReversalBelongsToItsColumn() {
        var resolver = AttributeMappingResolver()
        resolver.project["lateralG"] = AttributeMapping(source: "y_acc", reversed: true)
        #expect(resolver.resolved("lateralG").reversed == true)
        resolver.input["lateralG"] = AttributeMapping(source: "x_acc")
        #expect(resolver.resolved("lateralG").source == "x_acc")
        #expect(resolver.resolved("lateralG").reversed == nil)
        // Pinning only a display unit below keeps the column and its reversal.
        resolver.input["lateralG"] = AttributeMapping(displayUnit: "m/s²")
        #expect(resolver.resolved("lateralG").reversed == true)
    }
}
